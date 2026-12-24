#!/usr/bin/env python3
"""Seventh fresh held-out corpus for the wealth / insurance mail readers.

Writes test/fixtures/fresh_heldout_7/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt}. Seed 70261223.

Written without reading the readers (lib/core/engine/insurance_mail.dart,
deposit_mail.dart, deposit_banks.dart, depository_cas.dart, mail_wealth.dart),
their tests, any earlier held-out generator or any held-out fixture text. Only
the label field names and enum wire values were taken from batch 6's labels
and harness. Every person, policy, deposit, account and amount is made up.

Style of this batch (different on purpose from a typical generator): facts in
odd places (subject only, signature lines, attachment file names, image alt
text from HTML mail), plain text mail clients, ALL CAPS mails, very short SMS
style mails, long legal letters, two currencies in one mail, public sector
Indian banks and insurers, small finance and co-operative banks, UAE Islamic
banks and takaful, TPAs and brokers writing for an insurer, and hard negatives
that look like positives.

Labels say only what each mail's own words say. Label decisions follow batch 6
(see test/accuracy/fresh_heldout_7_test.dart for the list).

Run from the repo root: python3 tool/gen_fresh_heldout_7.py
"""

import datetime as dt
import json
import os
import random
import re

SEED = 70261223
R = random.Random(SEED)
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
OUT = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_7')

MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
       'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
         'August', 'September', 'October', 'November', 'December']


def days(n):
    return dt.timedelta(days=n)


def ordn(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f'{n}' + {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th')


def fdate(d, st):
    m3 = MON[d.month - 1]
    return {
        'dmy': f'{d.day:02d}/{d.month:02d}/{d.year}',
        'dmyd': f'{d.day:02d}-{d.month:02d}-{d.year}',
        'dmony': f'{d.day:02d}-{m3}-{d.year}',
        'dmony_sp': f'{d.day:02d} {m3} {d.year}',
        'dmon_up': f'{d.day:02d}-{m3.upper()}-{d.year}',
        'long': f'{MONTH[d.month - 1]} {d.day}, {d.year}',
        'ord': f'{ordn(d.day)} {MONTH[d.month - 1]} {d.year}',
        'ord_short': f'{ordn(d.day)} {m3} {d.year}',
        'iso': d.isoformat(),
        'dot': f'{d.day:02d}.{d.month:02d}.{d.year}',
        'compact': f'{d.day:02d}{m3.upper()}{d.year}',
        'dmonyy': f'{d.day:02d}-{m3}-{str(d.year)[2:]}',
        'day_long': f'{d.day} {MONTH[d.month - 1]} {d.year}',
    }[st]


DS_ALL = ['dmy', 'dmyd', 'dmony', 'dmony_sp', 'dmon_up', 'long', 'ord',
          'ord_short', 'iso', 'dot', 'day_long']


def ds():
    return R.choice(DS_ALL)


def ind_group(n):
    s = str(n)
    if len(s) <= 3:
        return s
    last3, rest = s[-3:], s[:-3]
    parts = []
    while len(rest) > 2:
        parts.insert(0, rest[-2:])
        rest = rest[:-2]
    if rest:
        parts.insert(0, rest)
    return ','.join(parts + [last3])


def inr(minor, st='rs'):
    r, p = divmod(minor, 100)
    dec = f'.{p:02d}'
    g = ind_group(r)
    opt = '' if p == 0 else dec
    return {
        'rs': f'Rs. {g}{dec}',
        'rs0': f'Rs {g}/-' if p == 0 else f'Rs {g}{dec}',
        'inr': f'INR {g}{dec}',
        'inrw': f'INR {r:,}{dec}',
        'sym': f'\u20b9{g}{opt}',
        'sym_sp': f'\u20b9 {g}{dec}',
        'plain': f'INR {r}{dec}',
        'rsdot': f'Rs.{r}{opt}',
        'caps': f'RS {g}{dec}',
        'rsg': f'Rs.{g}{opt}',
    }[st]


INR_ST = ['rs', 'rs0', 'inr', 'inrw', 'sym', 'sym_sp', 'plain', 'rsdot', 'rsg']


def ms_in():
    return R.choice(INR_ST)


def aed(minor, st='aed'):
    r, p = divmod(minor, 100)
    dec = f'.{p:02d}'
    opt = '' if p == 0 else dec
    return {
        'aed': f'AED {r:,}{dec}',
        'aed_nosp': f'AED{r:,}{dec}',
        'dhs': f'Dhs. {r:,}{dec}',
        'aed_plain': f'AED {r}{dec}',
        'aed_after': f'{r:,}{dec} AED',
        'dh': f'DH {r:,}{opt}',
        'aed_short': f'AED {r:,}{opt}',
    }[st]


AED_ST = ['aed', 'aed_nosp', 'dhs', 'aed_plain', 'aed_after', 'dh', 'aed_short']


def ms_ae():
    return R.choice(AED_ST)


ONES = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight',
        'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen',
        'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen']
TENS = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy',
        'Eighty', 'Ninety']


def _w99(n):
    if n < 20:
        return ONES[n]
    return (TENS[n // 10] + (' ' + ONES[n % 10] if n % 10 else '')).strip()


def _w999(n):
    h, rest = divmod(n, 100)
    out = []
    if h:
        out.append(ONES[h] + ' Hundred')
    if rest:
        out.append(_w99(rest))
    return ' '.join(out)


def words_in(n):
    """Indian style words for a whole rupee amount."""
    parts = []
    cr, n = divmod(n, 10000000)
    lk, n = divmod(n, 100000)
    th, n = divmod(n, 1000)
    if cr:
        parts.append(_w999(cr) + ' Crore')
    if lk:
        parts.append(_w99(lk) + ' Lakh')
    if th:
        parts.append(_w99(th) + ' Thousand')
    if n:
        parts.append(_w999(n))
    return ' '.join(parts)


def dg(n):
    return str(R.randint(1, 9)) + ''.join(str(R.randint(0, 9))
                                          for _ in range(n - 1))


def dz(n):
    return ''.join(str(R.randint(0, 9)) for _ in range(n))


def al(n):
    return ''.join(R.choice('ABCDEFGHJKLMNPQRSTUVWXYZ') for _ in range(n))


FIRST = ['Arjun', 'Meera', 'Farhan', 'Lakshmi', 'Rohit', 'Ayesha', 'Vikram',
         'Nisha', 'Omar', 'Priyanka', 'Sanjay', 'Fatima', 'Kiran', 'Deepa',
         'Imran', 'Anil', 'Sneha', 'Rahul', 'Zainab', 'Harish', 'Divya',
         'Suresh', 'Leila', 'Manoj', 'Gautam', 'Hana', 'Tarun', 'Bindu',
         'Yusuf', 'Revathi', 'Naveen', 'Sabitha', 'Karim', 'Ishaan']
LAST = ['Varkey', 'Iyer', 'Qureshi', 'Nair', 'Bhatt', 'Siddiqui', 'Rao',
        'Kulkarni', 'Haddad', 'Menon', 'Pillai', 'Chaudhary', 'Fernandes',
        'Rahman', 'Shetty', 'Joshi', 'Kapoor', 'Thakkar', 'Abraham', 'Dsouza',
        'Hegde', 'Mathew', 'Saleh', 'Gokhale', 'Banerjee', 'Sheikh', 'Kamath']


def person():
    return f'{R.choice(FIRST)} {R.choice(LAST)}'


def recv(country, lo=1, hi=22):
    d = dt.date(2026, 12, R.randint(lo, hi))
    tz = '+04:00' if country == 'AE' else '+05:30'
    return d, f'{d.isoformat()}T{R.randint(7, 21):02d}:{R.randint(0, 59):02d}:00{tz}'


def last4(s):
    return re.sub(r'[^A-Za-z0-9]', '', s)[-4:].upper()


def mask(s, keep=4, ch='X'):
    t = re.sub(r'[^A-Za-z0-9]', '', s)
    return ch * (len(t) - keep) + t[-keep:]


def case(source, country, tags, frm, subject, body, at, expect):
    return {
        'source': source,
        'country': country,
        'tags': tags,
        'from': frm,
        'subject': subject,
        'body': body,
        'received_at': at,
        'expect': expect,
    }


def clean(e):
    return {k: v for k, v in e.items() if v is not None}


# --------------------------------------------------------------- insurers

def _ins(name, aliases, short, domain, pol, country, kinds):
    return dict(name=name, aliases=aliases, short=short, domain=domain,
                pol=pol, country=country, kinds=kinds)


GEN = {'motor', 'home', 'travel', 'health'}
INS = [
    # India, life
    _ins('Life Insurance Corporation of India', ['life insurance corporation', 'lic'],
         'LIC', 'licindia.in', lambda: dg(9), 'IN', {'life'}),
    _ins('SBI Life Insurance Company Limited', ['sbi life'], 'SBI Life',
         'sbilife.co.in', lambda: '1' + al(1) + dg(9), 'IN', {'life'}),
    _ins('Axis Max Life Insurance Limited', ['axis max life', 'max life'],
         'Axis Max Life', 'axismaxlife.com', lambda: dg(9), 'IN', {'life'}),
    _ins('Kotak Mahindra Life Insurance Company Ltd.',
         ['kotak mahindra life', 'kotak life'], 'Kotak Life',
         'kotaklife.com', lambda: dg(8), 'IN', {'life'}),
    _ins('PNB MetLife India Insurance Company Limited', ['pnb metlife'],
         'PNB MetLife', 'pnbmetlife.com', lambda: dg(8), 'IN', {'life'}),
    _ins('Canara HSBC Life Insurance Company Limited',
         ['canara hsbc life', 'canara hsbc'], 'Canara HSBC Life',
         'canarahsbclife.com', lambda: dg(10), 'IN', {'life'}),
    # India, public sector general
    _ins('The New India Assurance Co. Ltd.', ['new india assurance', 'new india'],
         'New India Assurance', 'newindia.co.in', lambda: dg(20), 'IN', GEN),
    _ins('United India Insurance Company Limited',
         ['united india insurance', 'united india', 'uiic'], 'United India',
         'uiic.co.in', lambda: '5001' + dz(6) + 'P' + dz(9), 'IN', GEN),
    _ins('National Insurance Company Limited',
         ['national insurance company', 'national insurance', 'nicl'],
         'National Insurance', 'nic.co.in', lambda: dg(16), 'IN', GEN),
    _ins('The Oriental Insurance Company Limited', ['oriental insurance'],
         'Oriental Insurance', 'orientalinsurance.org.in',
         lambda: f'{dg(6)}/{R.randint(11, 48)}/2027/{dg(4)}', 'IN', GEN),
    # India, health and private general
    _ins('Star Health and Allied Insurance Co. Ltd.', ['star health'],
         'Star Health', 'starhealth.in',
         lambda: f'P/{dg(6)}/01/2027/{dz(6)}', 'IN', {'health'}),
    _ins('Niva Bupa Health Insurance Company Limited', ['niva bupa'],
         'Niva Bupa', 'nivabupa.com', lambda: dg(8), 'IN', {'health'}),
    _ins('Care Health Insurance Limited', ['care health'], 'Care Health',
         'careinsurance.com', lambda: dg(8), 'IN', {'health'}),
    _ins('Aditya Birla Health Insurance Co. Limited',
         ['aditya birla health', 'aditya birla'], 'Aditya Birla Health',
         'adityabirlacapital.com', lambda: f'GHI-26-{dg(7)}', 'IN', {'health'}),
    _ins('ManipalCigna Health Insurance Company Limited',
         ['manipalcigna', 'manipal cigna'], 'ManipalCigna',
         'manipalcigna.com', lambda: 'PROHLR' + dg(9), 'IN', {'health'}),
    _ins('HDFC ERGO General Insurance Company Limited', ['hdfc ergo'],
         'HDFC ERGO', 'hdfcergo.com',
         lambda: f'{dg(4)} {dz(4)} {dz(4)} {dz(4)}', 'IN', GEN),
    _ins('ICICI Lombard General Insurance Company Limited', ['icici lombard'],
         'ICICI Lombard', 'icicilombard.com',
         lambda: f'{dg(4)}/{dz(9)}', 'IN', GEN),
    _ins('Tata AIG General Insurance Company Limited', ['tata aig'],
         'Tata AIG', 'tataaig.com', lambda: dg(10), 'IN', GEN),
    _ins('Go Digit General Insurance Ltd.', ['go digit', 'digit'], 'Digit',
         'godigit.com', lambda: 'D' + dg(9), 'IN', GEN),
    _ins('Acko General Insurance Limited', ['acko'], 'ACKO', 'acko.com',
         lambda: 'DCOR' + dz(11), 'IN', {'motor', 'health'}),
    _ins('IFFCO-Tokio General Insurance Co. Ltd.', ['iffco tokio', 'iffco-tokio'],
         'IFFCO Tokio', 'iffcotokio.co.in', lambda: dg(8), 'IN', GEN),
    _ins('Royal Sundaram General Insurance Co. Limited', ['royal sundaram'],
         'Royal Sundaram', 'royalsundaram.in', lambda: 'VPC' + dz(10), 'IN',
         {'motor', 'health'}),
    # UAE
    _ins('Sukoon Insurance PJSC', ['sukoon', 'oman insurance'], 'Sukoon',
         'sukoon.com', lambda: f'{al(2)}/{dz(2)}/{dg(7)}', 'AE', GEN),
    _ins('Orient Insurance PJSC', ['orient insurance'], 'Orient',
         'insuranceuae.com', lambda: f'{dg(2)}-{dz(4)}-{dz(6)}', 'AE', GEN),
    _ins('Abu Dhabi National Insurance Company PJSC',
         ['abu dhabi national insurance', 'adnic'], 'ADNIC', 'adnic.ae',
         lambda: 'ADN' + dg(9), 'AE', GEN),
    _ins('GIG Gulf', ['gig gulf', 'gulf insurance group'], 'GIG Gulf',
         'giggulf.ae', lambda: 'GIG-' + dg(8), 'AE', GEN),
    _ins('Al Sagr National Insurance Company', ['al sagr'], 'Al Sagr',
         'alsagrins.ae', lambda: 'ASNIC/' + dg(6), 'AE', {'motor', 'home'}),
    _ins('RAK Insurance', ['rak insurance', 'ras al khaimah national insurance'],
         'RAK Insurance', 'rakinsurance.com', lambda: 'RAKI' + dg(8), 'AE', GEN),
    _ins('Dubai Insurance Company PSC', ['dubai insurance'], 'Dubai Insurance',
         'dubins.ae', lambda: 'DIC-' + dg(7), 'AE', GEN),
    _ins('Daman National Health Insurance Company',
         ['daman', 'national health insurance'], 'Daman', 'damanhealth.ae',
         lambda: 'DMN' + dg(10), 'AE', {'health'}),
    _ins('Al Ain Ahlia Insurance Company', ['al ain ahlia'], 'Al Ain Ahlia',
         'alaininsurance.com', lambda: 'AAA' + dg(8), 'AE', GEN),
    _ins('Union Insurance Company PJSC', ['union insurance'], 'Union Insurance',
         'unioninsuranceuae.com', lambda: 'UIC/' + dg(8), 'AE', GEN),
    _ins('Emirates Insurance Company PSC', ['emirates insurance'],
         'Emirates Insurance', 'eminsco.com', lambda: 'EIC' + dg(9), 'AE', GEN),
    _ins('Fidelity United Insurance Company', ['fidelity united'],
         'Fidelity United', 'fidelityunited.ae', lambda: 'FU' + dg(8), 'AE', GEN),
    _ins('Al Buhaira National Insurance Company', ['al buhaira', 'albuhaira'],
         'Al Buhaira', 'albuhaira.com', lambda: 'ABNIC-' + dg(7), 'AE', GEN),
]
TAKAFUL = [
    _ins('Salama Islamic Arab Insurance Company', ['salama'], 'Salama',
         'salama.ae', lambda: 'SAL' + dg(8), 'AE', GEN | {'life'}),
    _ins('Dubai Islamic Insurance and Reinsurance Company (Aman)',
         ['dubai islamic insurance', 'aman'], 'Aman', 'aman.ae',
         lambda: f'AMN/{dg(4)}/{dz(5)}', 'AE', GEN),
    _ins('Takaful Emarat Insurance PSC', ['takaful emarat'], 'Takaful Emarat',
         'takafulemarat.com', lambda: 'TE-' + dg(9), 'AE', {'health', 'life'}),
    _ins('Methaq Takaful Insurance Company', ['methaq'], 'Methaq',
         'methaq.ae', lambda: 'MTQ' + dg(7), 'AE', GEN),
    _ins('Noor Takaful', ['noor takaful'], 'Noor Takaful', 'noortakaful.com',
         lambda: 'NT' + dg(6) + 'K' + dz(2), 'AE', GEN | {'life'}),
    _ins('Abu Dhabi National Takaful Company PSC',
         ['abu dhabi national takaful', 'adnt'], 'ADNT', 'takaful.ae',
         lambda: 'ADNT' + dg(8), 'AE', GEN),
]
INS_ALL = INS + TAKAFUL


def pick_ins(country=None, kind=None, takaful=None, names=None):
    pool = INS_ALL
    if takaful is True:
        pool = TAKAFUL
    elif takaful is False:
        pool = INS
    if country:
        pool = [i for i in pool if i['country'] == country]
    if kind:
        pool = [i for i in pool if kind in i['kinds']]
    if names:
        pool = [i for i in pool if i['short'] in names]
    return R.choice(pool)


IN_PSU_GEN = ['New India Assurance', 'United India', 'National Insurance',
              'Oriental Insurance']

TPA_IN = ['Medi Assist Insurance TPA Pvt. Ltd.', 'MDIndia Health Insurance TPA Pvt. Ltd.',
          'Paramount Health Services & Insurance TPA Pvt. Ltd.',
          'Family Health Plan Insurance TPA Ltd.', 'Vidal Health Insurance TPA Pvt. Ltd.',
          'Raksha Health Insurance TPA Pvt. Ltd.', 'Ericson Insurance TPA Pvt. Ltd.']
TPA_AE = ['NAS Administration Services', 'NEXtCARE Claims Management',
          'MedNet UAE', 'Neuron LLC']


def ie(kind, ins, **kw):
    e = {'kind': kind}
    if kw.get('kind_alt'):
        e['kind_alt'] = kw.pop('kind_alt')
    kw.pop('kind_alt', None)
    e['insurer'] = ins['name']
    e['insurer_aliases'] = ins['aliases']
    e.update(kw)
    return clean(e)


def legal_tail_in():
    return R.choice([
        'Insurance is the subject matter of solicitation. For more details on risk factors, terms and conditions please read the sales brochure carefully before concluding a sale. Tax benefits are subject to changes in tax laws.',
        'BEWARE OF SPURIOUS PHONE CALLS AND FICTITIOUS / FRAUDULENT OFFERS. IRDAI is not involved in activities like selling insurance policies, announcing bonus or investment of premiums. Public receiving such phone calls are requested to lodge a police complaint.',
        'This e-mail and any files transmitted with it are confidential and intended solely for the use of the addressee. If you are not the intended recipient, please delete it and notify the sender. The Company accepts no liability for any damage caused by any virus transmitted by this e-mail.',
    ])


def legal_tail_ae():
    return R.choice([
        'This communication is issued by a company licensed by the Central Bank of the UAE. The information contained in this e-mail is confidential and may be legally privileged. If you have received it in error, please notify the sender immediately and delete it from your system.',
        'Please do not reply to this e-mail as this mailbox is not monitored. For assistance call our 24/7 helpline or visit any of our branches. Terms, conditions and exclusions apply as per the policy wording.',
        'Disclaimer: This message and any attachment are intended only for the named recipient. Any unauthorised review, use, disclosure or distribution is prohibited. Sharia compliance of takaful products is supervised by the Internal Sharia Supervisory Committee.',
    ])


# ======================================================= insurance positives
# ----------------------------------------------------------- renewal_due

def t_r_psu_motor():
    i = pick_ins(names=IN_PSU_GEN)
    d, at = recv('IN')
    due = d + days(R.randint(12, 50))
    pol = i['pol']()
    prem = R.randint(5200, 21000) * 100
    idv = R.randrange(250000, 900000, 5000) * 100
    ms = R.choice(['rs', 'rs0', 'inr', 'rsg'])
    show_si = R.random() < 0.5
    si_line = (f'Sum Insured (IDV)            : {inr(idv, ms)}' if show_si
               else f'Insured Declared Value       : {inr(idv, ms)}')
    reg = f"{R.choice(['MH', 'KA', 'KL', 'TN', 'GJ'])}-{R.randint(1, 50):02d}-{al(2)}-{dg(4)}"
    body = f"""Ref: RN/{dg(5)}/{d.year}
Date: {fdate(d, 'dmy')}

To,
{R.choice(['Shri', 'Smt.', 'Mr.', 'Ms.'])} {person()}
{R.randint(2, 90)}, {R.choice(['Shanti Nagar', 'Model Colony', 'Gandhi Road', 'Laxmi Park'])}

Sub: Renewal of Private Car Package Policy No. {pol}

Dear Sir / Madam,

We thank you for insuring your vehicle bearing registration number {reg} with {i['name']}. This is to inform you that the above policy falls due for renewal on {fdate(due, R.choice(['dmy', 'dmony', 'dot', 'ord']))}.

{si_line}
Renewal Premium (incl. GST)  : {inr(prem, ms)}
No Claim Bonus               : {R.choice(['20%', '25%', '35%', '45%', '50%'])}

You are requested to remit the renewal premium on or before the due date so that the cover continues without a break. In terms of Section 64VB of the Insurance Act, 1938, no risk can be assumed unless the premium is received in advance. If the vehicle has been transferred, please disregard this notice and inform this office in writing.

This is a computer generated notice and does not require a signature.

Divisional Manager
Divisional Office {R.randint(1, 30)}, {R.choice(['Pune', 'Kochi', 'Indore', 'Nagpur', 'Madurai'])}"""
    return case('renewal_due', 'IN', ['psu', 'legal_letter'] + (['idv_sum_insured'] if show_si else []),
                f"{i['short']} <renewals@{i['domain']}>",
                f'Renewal Notice - Policy No. {pol}', body, at,
                ie('renewal_due', i, policy_kind='motor', renews_on=due.isoformat(),
                   premium_minor=prem, currency='INR',
                   sum_insured_minor=idv if show_si else None, policy_last4=last4(pol)))


def t_r_takaful_motor():
    i = pick_ins(takaful=True, kind='motor')
    d, at = recv('AE')
    due = d + days(R.randint(8, 45))
    pol = i['pol']()
    base = R.randint(1100, 4200) * 100
    vat = base * 5 // 100
    tot = base + vat
    si = R.randrange(35000, 160000, 500) * 100
    ms = ms_ae()
    car = R.choice(['Toyota Corolla 2022', 'Nissan Patrol 2021', 'Kia Seltos 2023',
                    'Honda Accord 2020', 'Mitsubishi ASX 2024'])
    body = f"""Assalamu Alaikum {person()},

{car}, plate {R.choice(['Dubai', 'Sharjah', 'Abu Dhabi'])} {al(1)} {dg(5)}.

Your Motor Takaful certificate {pol} expires on {fdate(due, ds())}. To stay protected, please renew before the expiry date.

Renewal contribution: {aed(tot, ms)} (inclusive of 5% VAT of {aed(vat, ms)})
Sum covered (vehicle value): {aed(si, ms)}

You can renew through our app, or reply to this email and our team will call you.

Jazakum Allah khairan,
Customer Care, {i['name']}
800 {dg(4)}

{legal_tail_ae()}"""
    return case('renewal_due', 'AE', ['takaful', 'vat_total'],
                f"{i['short']} <care@{i['domain']}>",
                'Your takaful certificate is expiring soon', body, at,
                ie('renewal_due', i, policy_kind='motor', renews_on=due.isoformat(),
                   premium_minor=tot, currency='AED', sum_insured_minor=si,
                   policy_last4=last4(pol)))


def t_r_lic_caps():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    due = d + days(R.randint(3, 40))
    pol = i['pol']()
    prem = R.randint(2400, 48000) * 100 + R.choice([0, 0, 50])
    body = (f"DEAR POLICYHOLDER, PREMIUM OF {inr(prem, 'caps')} FOR POLICY NO {pol} "
            f"IS DUE ON {fdate(due, R.choice(['dmy', 'dmon_up', 'dmyd']))}. PLEASE PAY BEFORE "
            f"END OF GRACE PERIOD TO AVOID LAPSE. PAY VIA PORTAL / UPI / AGENT. "
            f"IGNORE IF ALREADY PAID. -{i['short'].upper()}")
    return case('renewal_due', 'IN', ['all_caps', 'sms_style'],
                f"{i['short']} <alerts@{i['domain']}>", 'PREMIUM DUE', body, at,
                ie('renewal_due', i, renews_on=due.isoformat(), premium_minor=prem,
                   currency='INR', policy_last4=last4(pol)))


def t_r_broker_health():
    i = pick_ins(country='IN', kind='health', takaful=False)
    d, at = recv('IN', 5, 22)
    due = dt.date(2027, 1, R.randint(2, 28))
    pol = i['pol']()
    prem = R.randint(9000, 46000) * 100
    si_lakh = R.choice([5, 10, 15, 25, 50, 100])
    si_txt = {5: 'Rs 5 Lakh', 10: 'Rs 10 Lacs', 15: 'Rs. 15 Lakhs', 25: 'Rs 25 Lacs',
              50: 'Rs. 50 Lakh', 100: 'Rs. 1 Cr'}[si_lakh]
    broker = R.choice(['Policybazaar', 'InsuranceDekho', 'Turtlemint'])
    first = R.choice(FIRST)
    yl = f'{ordn(due.day)} {MON[due.month - 1]}' if R.random() < 0.5 else f'{due.day} {MONTH[due.month - 1]}'
    body = f"""Hi {first},

Quick reminder from {broker}, your insurance broker, on behalf of {i['name']}.

Plan: {R.choice(['Optima Secure', 'Family Shield', 'Supreme Care', 'Health Plus Floater', 'Assure Gold'])} | Cover: {si_txt} | Members: {R.choice(['2 adults', '2 adults + 1 child', 'Self', '2 adults + 2 children'])}
Policy no. {pol}
Renewal premium: {inr(prem, R.choice(['sym', 'rs', 'inr']))} (incl. GST)
Expires on: {yl}

Renew in two minutes and keep your waiting period benefits. Skip it and you start over.

[Renew now]

{broker} Insurance Brokers Pvt. Ltd. | Composite broker, IRDAI licence no. {dg(3)} | Valid till {R.randint(2027, 2029)}"""
    return case('renewal_due', 'IN', ['broker', 'yearless_date', 'sum_insured_words'],
                f'{broker} <renewals@{broker.lower()}.com>',
                f"{first}, your {i['short']} health plan expires on {yl}", body, at,
                ie('renewal_due', i, policy_kind='health', renews_on=due.isoformat(),
                   premium_minor=prem, currency='INR',
                   sum_insured_minor=si_lakh * 100000 * 100, policy_last4=last4(pol)))


def t_r_grace():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN', 10, 22)
    due = d - days(R.randint(6, 25))
    grace_end = due + days(30)
    pol = i['pol']()
    prem = R.randint(900, 9000) * 100
    term = R.random() < 0.5
    plan = R.choice(['Smart Shield Term Plan', 'eTerm Secure', 'Saral Jeevan Bima (term plan)']) if term \
        else R.choice(['Assured Wealth Plan', 'Guaranteed Income Plan'])
    body = f"""Dear {person()},

We have not yet received the premium of {inr(prem, ms_in())} which fell due on {fdate(due, ds())} under your policy {pol} ({plan}).

Your policy is now in its grace period, which ends on {fdate(grace_end, ds())}. Life cover continues during the grace period. If the premium is not paid by then, the policy will lapse and the cover will stop.

Pay now through our website, the app, or at any branch.

Warm regards,
Renewals Team
{i['name']}

{legal_tail_in()}"""
    return case('renewal_due', 'IN', ['grace_period'] + (['term'] if term else []),
                f"{i['short']} <service@{i['domain']}>",
                f'Grace period reminder for policy {mask(pol)}', body, at,
                ie('renewal_due', i, policy_kind='life_term' if term else None,
                   renews_on=due.isoformat(), premium_minor=prem, currency='INR',
                   policy_last4=last4(pol)))


def t_r_lapse_revival():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, kind='life') if c == 'IN' else pick_ins(takaful=True, kind='life')
    d, at = recv(c)
    pol = i['pol']()
    due = d - days(R.randint(45, 120))
    body = f"""Dear Policyholder,

Policy number: {pol}

We regret to inform you that your policy has lapsed because the premium due on {fdate(due, ds())} was not paid within the grace period. Life cover under the policy has stopped.

The good news: you can revive the policy within five years from the date of the first unpaid premium by paying all arrears with interest, and a declaration of good health. Call us or visit a branch to know the revival amount.

Sincerely,
Policy Servicing
{i['name']}"""
    return case('renewal_due', c, ['lapse_revival'],
                f"{i['short']} <servicing@{i['domain']}>",
                'Your policy has lapsed - revive it today', body, at,
                ie('renewal_due', i, kind_alt='policy_ended', policy_last4=last4(pol)))


def t_r_subject_only():
    c = R.choice(['IN', 'AE'])
    kind = R.choice(['home', 'motor', 'health'])
    i = pick_ins(country=c, kind=kind, takaful=False)
    d, at = recv(c)
    due = d + days(R.randint(14, 60))
    pol = i['pol']()
    prem = R.randint(700, 5200) * 100
    amt = aed(prem, 'aed') if c == 'AE' else inr(prem, 'inr')
    word = {'home': 'Home', 'motor': 'Motor', 'health': 'Health'}[kind]
    subj = f'{word} renewal due {fdate(due, "dmony")} | Policy {pol} | {amt}'
    body = f"""Dear Customer,

Please find attached your renewal notice. Kindly contact us for any queries.

Regards,
{i['name']}
Retail Lines

Attachment: Renewal_Notice.pdf"""
    return case('renewal_due', c, ['subject_only', 'attachment'],
                f"{i['short']} <noreply@{i['domain']}>", subj, body, at,
                ie('renewal_due', i, policy_kind=kind, renews_on=due.isoformat(),
                   premium_minor=prem, currency='AED' if c == 'AE' else 'INR',
                   policy_last4=last4(pol)))


def t_r_alt_text():
    i = pick_ins(country='AE', kind='health')
    d, at = recv('AE')
    due = d + days(R.randint(10, 50))
    pol = i['pol']()
    prem = R.randint(1800, 14000) * 100
    body = f"""[image: {i['short']} logo]

Hello {R.choice(FIRST)},

Your health policy renews soon.

[image: Renewal premium {aed(prem, 'aed')}]

Policy number: {pol}
Renewal date: {fdate(due, ds())}

[image: Renew now]

You are receiving this email because you hold a policy with us. Unsubscribe from marketing emails.
{i['name']}"""
    return case('renewal_due', 'AE', ['alt_text', 'html_to_text'],
                f"{i['short']} <hello@{i['domain']}>", 'Time to renew', body, at,
                ie('renewal_due', i, policy_kind='health', renews_on=due.isoformat(),
                   premium_minor=prem, currency='AED', policy_last4=last4(pol)))


def t_r_multi():
    i = pick_ins(country='IN', names=['HDFC ERGO', 'ICICI Lombard', 'Tata AIG', 'IFFCO Tokio'])
    d, at = recv('IN')
    due1 = d + days(R.randint(15, 40))
    due2 = due1 + days(R.randint(3, 20))
    p1, p2 = i['pol'](), i['pol']()
    a1, a2 = R.randint(8000, 30000) * 100, R.randint(3000, 15000) * 100
    ms = ms_in()
    body = f"""Dear {person()},

The following policies held by you with {i['name']} are due for renewal:

1. Health Insurance (Family Floater)
   Policy No: {p1}
   Renewal Date: {fdate(due1, 'dmy')}
   Premium: {inr(a1, ms)}

2. Two Wheeler Package
   Policy No: {p2}
   Renewal Date: {fdate(due2, 'dmy')}
   Premium: {inr(a2, ms)}

Renew both together on our website to avoid a break in cover.

Team {i['short']}"""
    return case('renewal_due', 'IN', ['multi_policy'],
                f"{i['short']} <renewals@{i['domain']}>",
                'Your policies are due for renewal', body, at,
                ie('renewal_due', i, policy_kind='health', renews_on=due1.isoformat(),
                   premium_minor=a1, currency='INR', policy_last4=last4(p1)))


def t_r_home_legal():
    i = pick_ins(country='AE', kind='home', takaful=False)
    d, at = recv('AE')
    due = d + days(R.randint(20, 60))
    pol = i['pol']()
    prem = R.randint(450, 2400) * 100 + R.choice([0, 25, 50])
    si = R.randrange(100000, 600000, 10000) * 100
    ms = ms_ae()
    body = f"""RENEWAL INVITATION - HOME CONTENTS AND PERSONAL BELONGINGS

Dear {person()},

Re: Policy {pol}, {R.choice(['Apartment 1204, Marina Gate', 'Villa 18, Arabian Ranches', 'Flat 507, Al Nahda 2', 'Unit 33, JVC District 12'])}

1. We write to invite renewal of the above policy for a further period of twelve months.

2. The terms on which we are prepared to renew are set out in the enclosed schedule and are subject to there being no material change in the risk. You are under a duty to disclose any fact that may influence our assessment of the risk. Failure to do so may entitle us to avoid the policy.

3. Contents sum insured: {aed(si, ms)}. Renewal premium payable: {aed(prem, ms)} inclusive of VAT.

4. Where the sum insured is less than the full value of the property, the average condition will apply and any claim may be reduced proportionately.

5. Your current period of insurance expires on {fdate(due, ds())}. Cover will not be renewed automatically unless payment is received.

6. Complaints may be referred to the Insurance Dispute Resolution Committee in accordance with the regulations issued by the Central Bank of the UAE.

Yours faithfully,
Personal Lines Underwriting
{i['name']}"""
    return case('renewal_due', 'AE', ['legal_letter', 'long'],
                f"{i['short']} Underwriting <pl.renewals@{i['domain']}>",
                f'Renewal invitation {pol}', body, at,
                ie('renewal_due', i, policy_kind='home', renews_on=due.isoformat(),
                   premium_minor=prem, currency='AED', sum_insured_minor=si,
                   policy_last4=last4(pol)))


def t_r_term_due():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    due = d + days(R.randint(10, 45))
    pol = i['pol']()
    prem = R.randint(600, 4000) * 100
    sa = R.choice([50, 75, 100, 150, 200]) * 100000 * 100
    ms = R.choice(['rs', 'rsg', 'inr'])
    lines = [
        f'Policy Number      : {pol}',
        f"Plan Name          : {R.choice(['Smart Secure Plus Term Plan', 'iSecure Term Plan', 'Protect Life Term Plan'])}",
        f'Life Assured       : {person()}',
        f'Sum Assured        : {inr(sa, ms)}',
        f'Modal Premium      : {inr(prem, ms)}',
        f'Premium Due Date   : {fdate(due, "dmy")}',
        'Mode               : Monthly',
    ]
    R.shuffle(lines)
    body = 'PREMIUM DUE NOTICE\n\nDear Customer,\n\nYour next premium is due. Details below.\n\n' + \
        '\n'.join(lines) + f"\n\nPlease ensure sufficient balance for auto debit, or pay online.\n\n{i['name']}\n\n{legal_tail_in()}"
    return case('renewal_due', 'IN', ['term', 'table', 'shuffled_lines'],
                f"{i['short']} <premiumdue@{i['domain']}>",
                'Premium Due Notice', body, at,
                ie('renewal_due', i, policy_kind='life_term', renews_on=due.isoformat(),
                   premium_minor=prem, currency='INR', sum_insured_minor=sa,
                   policy_last4=last4(pol)))


def t_r_travel_annual():
    i = pick_ins(country='AE', kind='travel', takaful=False)
    d, at = recv('AE')
    due = d + days(R.randint(10, 40))
    pol = i['pol']()
    prem = R.randint(190, 900) * 100
    body = f"""Dear {person()},

Your Annual Multi Trip travel insurance {pol} is coming up for renewal on {fdate(due, ds())}.

Area of cover: Worldwide excluding USA and Canada
Medical expenses limit: USD {R.choice(['50,000', '100,000', '250,000'])}
Renewal premium: {aed(prem, ms_ae())}

Renew now so your next trip is covered from day one.

Travel Desk, {i['name']}"""
    return case('renewal_due', 'AE', ['two_currencies', 'travel'],
                f"{i['short']} Travel <travel@{i['domain']}>",
                'Renew your annual travel cover', body, at,
                ie('renewal_due', i, policy_kind='travel', renews_on=due.isoformat(),
                   premium_minor=prem, currency='AED', policy_last4=last4(pol)))


# ----------------------------------------------------------- premium_paid

def t_p_lic_receipt():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    paid = d - days(R.randint(0, 3))
    nxt = paid.replace(year=paid.year + 1)
    pol = i['pol']()
    prem = R.randint(6000, 60000) * 100
    body = f"""PREMIUM RECEIPT

Receipt No.: {al(1)}{dg(9)}
Date of receipt: {fdate(paid, 'dmy')}

Received with thanks from {person()} a sum of {inr(prem, 'rs')} (Rupees {words_in(prem // 100)} only) towards renewal premium under Policy No. {pol}.

Mode: Yearly    Next Due: {fdate(nxt, 'dmy')}
Payment through: {R.choice(['UPI', 'Net banking', 'Debit card', 'NACH'])}

This receipt is valid subject to realisation. Please preserve it for income tax purposes.

{i['name']}
Branch {dg(3)}"""
    return case('premium_paid', 'IN', ['receipt', 'amount_in_words', 'next_due'],
                f"{i['short']} <receipts@{i['domain']}>",
                f'Premium receipt for policy {pol}', body, at,
                ie('premium_paid', i, renews_on=nxt.isoformat(), paid_on=paid.isoformat(),
                   premium_minor=prem, currency='INR', policy_last4=last4(pol)))


def t_p_uae_health():
    i = pick_ins(country='AE', kind='health')
    d, at = recv('AE')
    paid = d - days(R.randint(0, 2))
    pol = i['pol']()
    prem = R.randint(1500, 18000) * 100
    lines = [f'Amount: {aed(prem, ms_ae())}', f'Date: {fdate(paid, "dmy")}',
             f'Policy: {pol}', f'Reference: PAY{dg(10)}']
    R.shuffle(lines)
    body = 'Payment confirmation\n\nThank you. We have received your health insurance payment.\n\n' + \
        '\n'.join(lines) + f"\n\n{i['name']}"
    return case('premium_paid', 'AE', ['plain_text', 'shuffled_lines'],
                f"{i['short']} Payments <payments@{i['domain']}>",
                'Payment confirmation', body, at,
                ie('premium_paid', i, policy_kind='health', paid_on=paid.isoformat(),
                   premium_minor=prem, currency='AED', policy_last4=last4(pol)))


def t_p_sms():
    i = pick_ins(country='IN', takaful=False)
    d, at = recv('IN')
    paid = d - days(R.randint(0, 2))
    pol = i['pol']()
    prem = R.randint(900, 25000) * 100
    body = (f"{inr(prem, 'rsdot')} recd for Policy {mask(pol)} ({i['short']}) on "
            f"{fdate(paid, 'dmonyy')}. Thank you.")
    return case('premium_paid', 'IN', ['sms_style', 'masked_policy'],
                f"{i['short']} <sms@{i['domain']}>", 'Payment received', body, at,
                ie('premium_paid', i, paid_on=paid.isoformat(), premium_minor=prem,
                   currency='INR', policy_last4=last4(pol)))


def t_p_caps_psu():
    i = pick_ins(names=IN_PSU_GEN)
    d, at = recv('IN')
    paid = d - days(R.randint(0, 4))
    pol = i['pol']()
    prem = R.randint(4000, 32000) * 100
    body = f"""PREMIUM RECEIPT
RECEIPT NO {dg(12)}
POLICY NO {pol}
PRODUCT MEDICLAIM / HEALTH INSURANCE
AMOUNT {inr(prem, 'caps')}
DATE OF PAYMENT {fdate(paid, 'dmon_up')}
INSURED {person().upper()}
{i['name'].upper()}"""
    return case('premium_paid', 'IN', ['all_caps', 'psu'],
                f"{i['short']} <noreply@{i['domain']}>",
                'PREMIUM RECEIPT', body, at,
                ie('premium_paid', i, policy_kind='health', paid_on=paid.isoformat(),
                   premium_minor=prem, currency='INR', policy_last4=last4(pol)))


def t_p_nri_two_cur():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('AE')
    paid = d - days(R.randint(0, 3))
    nxt = paid.replace(year=paid.year + 1)
    pol = i['pol']()
    prem = R.randint(20000, 90000) * 100
    aedv = round(prem / 22.65)
    savings = R.random() < 0.5
    body = f"""Dear {person()},

Thank you for your premium payment from overseas.

Policy: {pol} ({'Guaranteed Savings Plan' if savings else 'Life Insurance Plan'})
Premium paid: {inr(prem, 'inr')} (AED {aedv // 100:,}.{aedv % 100:02d} debited from your UAE card)
Payment date: {fdate(paid, ds())}
Next premium due date: {fdate(nxt, ds())}

NRI customers can now pay premiums in AED through our partner exchange houses.

{i['name']}"""
    return case('premium_paid', 'IN', ['two_currencies', 'nri'] + (['savings'] if savings else []),
                f"{i['short']} NRI Desk <nri@{i['domain']}>",
                'Premium received - thank you', body, at,
                ie('premium_paid', i, policy_kind='life_savings' if savings else None,
                   renews_on=nxt.isoformat(), paid_on=paid.isoformat(),
                   premium_minor=prem, currency='INR', policy_last4=last4(pol)))


def t_p_broker_uae():
    i = pick_ins(country='AE', kind='motor')
    d, at = recv('AE')
    paid = d - days(R.randint(0, 2))
    pol = i['pol']()
    prem = R.randint(900, 4500) * 100
    broker = R.choice(['InsuranceMarket.ae', 'Yallacompare', 'Policybazaar.ae'])
    body = f"""Hi {R.choice(FIRST)},

We've received your payment of {aed(prem, ms_ae())} on {fdate(paid, ds())} for your {i['name']} comprehensive motor policy.

Policy no.: {pol}

Your policy documents will arrive from the insurer shortly. Keep this email as proof of payment.

Cheers,
Team {broker}
(Insurance broker regulated by the Central Bank of the UAE)"""
    return case('premium_paid', 'AE', ['broker'],
                f"{broker} <support@{broker.lower().replace('.ae', '')}.ae>",
                'Payment received', body, at,
                ie('premium_paid', i, policy_kind='motor', paid_on=paid.isoformat(),
                   premium_minor=prem, currency='AED', policy_last4=last4(pol)))


def t_p_attachment():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, takaful=False)
    d, at = recv(c)
    paid = d - days(R.randint(0, 3))
    pol = re.sub(r'[^A-Za-z0-9]', '', i['pol']())
    prem = R.randint(500, 9000) * 100
    amt = aed(prem, ms_ae()) if c == 'AE' else inr(prem, ms_in())
    body = f"""Hello,

Thank you, we received your premium of {amt} on {fdate(paid, ds())}. Your receipt is attached.

Best regards,
Customer Service
{i['name']}

Attachments:
Premium_Receipt_{pol}.pdf (64 KB)"""
    return case('premium_paid', c, ['attachment_name'],
                f"{i['short']} <service@{i['domain']}>", 'Your premium receipt', body, at,
                ie('premium_paid', i, paid_on=paid.isoformat(), premium_minor=prem,
                   currency='AED' if c == 'AE' else 'INR', policy_last4=last4(pol)))


def t_p_takaful_contrib():
    i = pick_ins(takaful=True)
    d, at = recv('AE')
    paid = d - days(R.randint(0, 3))
    pol = i['pol']()
    prem = R.randint(600, 6000) * 100 + R.choice([0, 50])
    body = f"""Dear Participant,

We acknowledge with thanks receipt of your takaful contribution.

Certificate No. {pol}
Contribution received {aed(prem, ms_ae())}
Value date {fdate(paid, ds())}

Your contribution is invested in the participants' takaful fund in line with Sharia principles.

{i['name']}"""
    return case('premium_paid', 'AE', ['takaful', 'contribution'],
                f"{i['short']} <contributions@{i['domain']}>",
                'Contribution received', body, at,
                ie('premium_paid', i, paid_on=paid.isoformat(), premium_minor=prem,
                   currency='AED', policy_last4=last4(pol)))


def t_p_nach():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    paid = d - days(R.randint(0, 3))
    nxt = (paid.replace(day=1) + days(32)).replace(day=paid.day)
    pol = i['pol']()
    prem = R.randint(700, 5000) * 100
    body = f"""Dear {person()},

Your monthly premium of {inr(prem, ms_in())} for {R.choice(['Click 2 Protect Term Plan', 'Saral Term Plan', 'Smart Term Shield'])} (policy {pol}) has been successfully collected through NACH auto debit on {fdate(paid, ds())}.

Your next premium of the same amount will be collected on {fdate(nxt, ds())}.

Regards,
{i['short']}"""
    return case('premium_paid', 'IN', ['nach', 'term', 'next_due'],
                f"{i['short']} <autodebit@{i['domain']}>",
                'Premium collected successfully', body, at,
                ie('premium_paid', i, policy_kind='life_term', renews_on=nxt.isoformat(),
                   paid_on=paid.isoformat(), premium_minor=prem, currency='INR',
                   policy_last4=last4(pol)))


# ----------------------------------------------------------- policy_issued

def t_i_health_schedule():
    i = pick_ins(country='IN', kind='health', takaful=False)
    d, at = recv('IN')
    start = d + days(R.randint(0, 12))
    end = start.replace(year=start.year + 1) - days(1)
    pol = i['pol']()
    prem = R.randint(8000, 52000) * 100
    si = R.choice([3, 5, 7, 10, 20]) * 100000 * 100
    ms = R.choice(['rs', 'rsg', 'inr'])
    body = f"""POLICY SCHEDULE

Policy Number          : {pol}
Product                : {R.choice(['Family Health Optima', 'Comprehensive Health', 'Senior Citizens Red Carpet', 'Care Supreme'])} Insurance Policy
Period of Insurance    : From {fdate(start, 'dmy')} 00:00 Hrs To {fdate(end, 'dmy')} Midnight
Proposer               : {person()}
Sum Insured            : {inr(si, ms)}
Cumulative Bonus       : Nil
Total Premium (incl. GST) : {inr(prem, ms)}

Insured Persons
1. {person()}   Self    DOB {R.randint(1, 28):02d}/{R.randint(1, 12):02d}/{R.randint(1965, 1995)}
2. {person()}   Spouse  DOB {R.randint(1, 28):02d}/{R.randint(1, 12):02d}/{R.randint(1965, 1995)}

IMPORTANT: Please check the details above. If you find any discrepancy, inform us within 15 days of receipt. You have a free look period of 30 days from the date of receipt of the policy document to review the terms and conditions.

Pre-existing diseases are covered after a waiting period of 36 months. Specific illnesses carry a waiting period of 24 months.

{i['name']}
{legal_tail_in()}"""
    return case('policy_issued', 'IN', ['schedule', 'long'],
                f"{i['short']} <policy@{i['domain']}>",
                f'Your policy document - {pol}', body, at,
                ie('policy_issued', i, policy_kind='health', start_on=start.isoformat(),
                   premium_minor=prem, currency='INR', sum_insured_minor=si,
                   policy_last4=last4(pol)))


def t_i_uae_motor_cert():
    i = pick_ins(country='AE', kind='motor')
    d, at = recv('AE')
    start = d + days(R.randint(0, 15))
    pol = i['pol']()
    base = R.randint(800, 4200) * 100
    vat = base * 5 // 100
    si = R.randrange(30000, 220000, 1000) * 100
    ms = ms_ae()
    body = f"""Motor Insurance Certificate

Insured: {person()}
Vehicle: {R.choice(['Hyundai Tucson', 'Toyota Land Cruiser', 'Tesla Model 3', 'Lexus ES', 'MG ZS'])} {R.randint(2019, 2025)}, chassis {al(3)}{dz(14)}
Cover: Comprehensive with agency repair
Effective from: {fdate(start, ds())}
Certificate / Policy No.: {pol}
Sum insured: {aed(si, ms)}
Premium {aed(base, ms)} + VAT {aed(vat, ms)} = Total {aed(base + vat, ms)}

Valid in the UAE and Oman (orange card on request).

{i['name']}"""
    return case('policy_issued', 'AE', ['certificate', 'vat_total'],
                f"{i['short']} Motor <motor@{i['domain']}>",
                'Your motor insurance certificate', body, at,
                ie('policy_issued', i, policy_kind='motor', start_on=start.isoformat(),
                   premium_minor=base + vat, currency='AED', sum_insured_minor=si,
                   policy_last4=last4(pol)))


def t_i_renewed_schedule():
    c = R.choice(['IN', 'AE'])
    kind = R.choice(['motor', 'health', 'home'])
    i = pick_ins(country=c, kind=kind)
    d, at = recv(c)
    start = d + days(R.randint(1, 20))
    end = start.replace(year=start.year + 1) - days(1)
    pol = i['pol']()
    prem = R.randint(900, 9000) * 100 if c == 'AE' else R.randint(5000, 40000) * 100
    amt = aed(prem, ms_ae()) if c == 'AE' else inr(prem, ms_in())
    word = {'motor': 'motor', 'health': 'health', 'home': 'home'}[kind]
    body = f"""Thank you for renewing with us, {R.choice(FIRST)}.

Your renewed {word} insurance policy is attached.

New policy number: {pol}
Period: {fdate(start, 'dmony_sp')} to {fdate(end, 'dmony_sp')}
Premium paid: {amt}

Nothing else to do. Save this email for your records.

{i['name']}"""
    return case('policy_issued', c, ['renewed_schedule'],
                f"{i['short']} <renewals@{i['domain']}>",
                'Your policy has been renewed', body, at,
                ie('policy_issued', i, kind_alt='premium_paid', policy_kind=kind,
                   start_on=start.isoformat(), premium_minor=prem,
                   currency='AED' if c == 'AE' else 'INR', policy_last4=last4(pol)))


def t_i_travel_two_cur():
    i = pick_ins(country='AE', kind='travel')
    d, at = recv('AE')
    start = d + days(R.randint(3, 25))
    end = start + days(R.randint(5, 21))
    pol = i['pol']()
    prem = R.randint(60, 600) * 100 + R.choice([0, 50])
    body = f"""Your travel insurance is confirmed.

Policy number {pol}
Destination: {R.choice(['Schengen countries', 'United Kingdom', 'Japan', 'India and Sri Lanka'])}
Travel dates: {fdate(start, 'dmy')} - {fdate(end, 'dmy')}
Medical cover: EUR {R.choice(['30,000', '50,000', '100,000'])}
Premium charged: {aed(prem, ms_ae())}

Please carry a copy of this certificate for your visa application.

{i['name']}"""
    return case('policy_issued', 'AE', ['two_currencies', 'travel'],
                f"{i['short']} <travel@{i['domain']}>",
                'Travel insurance certificate', body, at,
                ie('policy_issued', i, policy_kind='travel', start_on=start.isoformat(),
                   premium_minor=prem, currency='AED', policy_last4=last4(pol)))


def t_i_term_welcome():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    start = d - days(R.randint(1, 10))
    nxt = start.replace(year=start.year + 1)
    pol = i['pol']()
    prem = R.randint(9000, 40000) * 100
    sa_choice = R.choice([('Rs 1 Cr', 10000000), ('Rs. 50 Lakh', 5000000),
                          ('Rs 2 Crore', 20000000), ('Rs. 75 Lacs', 7500000)])
    body = f"""Welcome to the {i['short']} family!

Dear {person()},

Congratulations, your term insurance policy has been issued.

Your policy at a glance
- Policy number: {pol}
- Policy commencement date: {fdate(start, ds())}
- Sum assured: {sa_choice[0]}
- Annual premium: {inr(prem, ms_in())}
- Next premium due date: {fdate(nxt, ds())}
- Policy term: {R.choice([20, 25, 30, 35])} years

Your policy document and benefit illustration are attached. You have a free look period of 30 days.

{i['name']}

{legal_tail_in()}"""
    return case('policy_issued', 'IN', ['welcome_kit', 'term', 'sum_insured_words'],
                f"{i['short']} <welcome@{i['domain']}>",
                'Welcome! Your policy is issued', body, at,
                ie('policy_issued', i, policy_kind='life_term', renews_on=nxt.isoformat(),
                   start_on=start.isoformat(), premium_minor=prem, currency='INR',
                   sum_insured_minor=sa_choice[1] * 100, policy_last4=last4(pol)))


def t_i_bancassurance():
    i = pick_ins(country='AE', kind='home', takaful=False)
    d, at = recv('AE')
    start = d + days(R.randint(0, 10))
    pol = i['pol']()
    prem = R.randint(350, 1800) * 100
    bank = R.choice(['Mashreq', 'Emirates NBD', 'RAKBANK', 'ADCB'])
    body = f"""Dear Valued Customer,

Thank you for buying home insurance through {bank}.

Your policy has been issued by {i['name']}, our insurance partner. {bank} acts as a distributor only; the policy is underwritten by the insurer.

Policy number: {pol}
Cover starts: {fdate(start, ds())}
Annual premium: {aed(prem, ms_ae())}

For claims, please contact the insurer directly on the number in your policy wording.

{bank} Bancassurance Team"""
    return case('policy_issued', 'AE', ['bancassurance', 'sender_is_bank'],
                f"{bank} <bancassurance@{bank.lower().replace(' ', '')}.ae>",
                'Your home insurance policy is issued', body, at,
                ie('policy_issued', i, policy_kind='home', start_on=start.isoformat(),
                   premium_minor=prem, currency='AED', policy_last4=last4(pol)))


def t_i_short_signature():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, kind='motor', takaful=False)
    d, at = recv(c)
    start = d + days(R.randint(0, 10))
    pol = i['pol']()
    prem = R.randint(600, 3000) * 100 if c == 'AE' else R.randint(2500, 15000) * 100
    amt = aed(prem, 'aed') if c == 'AE' else inr(prem, 'sym')
    body = f"""Policy issued. Schedule attached.

--
Premium collected: {amt} | Start {fdate(start, 'dmy')} | {i['name']}
Attached: Policy_Schedule_{re.sub(r'[^A-Za-z0-9]', '', pol)}.pdf"""
    return case('policy_issued', c, ['signature_facts', 'attachment_name', 'very_short'],
                f"{i['short']} <docs@{i['domain']}>", 'Motor policy', body, at,
                ie('policy_issued', i, policy_kind='motor', start_on=start.isoformat(),
                   premium_minor=prem, currency='AED' if c == 'AE' else 'INR',
                   policy_last4=last4(pol)))


# ----------------------------------------------------------- claim_update

def t_c_tpa_settled():
    i = pick_ins(country='IN', kind='health', takaful=False)
    tpa = R.choice(TPA_IN)
    d, at = recv('IN')
    pol = i['pol']()
    claimed = R.randint(15000, 180000) * 100
    approved = claimed - R.randint(500, 12000) * 100
    ms = ms_in()
    body = f"""Dear {person()},

Sub: Settlement of reimbursement claim

Claim ID          : {al(2)}{dg(8)}
Policy No.        : {pol}
Insurer           : {i['name']}
Patient           : {person()}
Hospital          : {R.choice(['Sunrise Multispeciality Hospital', 'Lakeview Medical Centre', 'Shree Sai Nursing Home'])}
Amount Claimed    : {inr(claimed, ms)}
Amount Settled    : {inr(approved, ms)}
UTR / NEFT Ref    : {al(4)}{dg(12)}

The settled amount has been credited to your bank account registered with us. Deductions, if any, are explained in the attached settlement letter.

Regards,
Claims Department
{tpa}
(Third Party Administrator for {i['short']})"""
    return case('claim_update', 'IN', ['tpa', 'settled'],
                f"{tpa.split(' ')[0]} TPA <claims@{tpa.split(' ')[0].lower()}tpa.com>",
                'Claim settled', body, at,
                ie('claim_update', i, claim_status='paid', claim_amount_minor=approved,
                   currency='INR', policy_last4=last4(pol)))


def t_c_uae_rejected():
    i = pick_ins(country='AE', kind='health')
    tpa = R.choice(TPA_AE)
    d, at = recv('AE')
    pol = i['pol']()
    claimed = R.randint(150, 4800) * 100
    body = f"""Dear Member,

Your reimbursement claim {dg(9)} under policy {pol} ({i['name']}) for {aed(claimed, ms_ae())} has been rejected.

Reason: {R.choice(['Treatment not covered under your plan (cosmetic procedure).', 'Claim submitted after 90 days from date of service.', 'Pre-existing condition not declared at enrolment.'])}

If you disagree with this decision you may appeal within 30 days by replying with supporting medical reports.

{tpa}
Claims administrator on behalf of {i['short']}"""
    return case('claim_update', 'AE', ['tpa', 'rejected'],
                f"{tpa} <claims@{tpa.split(' ')[0].lower()}.ae>",
                'Claim decision', body, at,
                ie('claim_update', i, policy_kind='health', claim_status='rejected',
                   claim_amount_minor=claimed, currency='AED', policy_last4=last4(pol)))


def t_c_submitted_motor():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, kind='motor', takaful=False)
    d, at = recv(c)
    pol = i['pol']()
    claimed = R.randint(1500, 9000) * 100 if c == 'AE' else R.randint(12000, 90000) * 100
    amt = aed(claimed, ms_ae()) if c == 'AE' else inr(claimed, ms_in())
    body = f"""Your motor claim has been registered.

Claim number: CL{dg(9)}
Policy number: {pol}
Date of accident: {fdate(d - days(R.randint(1, 5)), 'dmy')}
Claimed amount (estimate): {amt}
Garage: {R.choice(['Al Tayer Motors Bodyshop', 'Galadari Service Centre', 'Kothari Motors', 'Popular Hyundai Workshop'])}

A surveyor will contact you within 48 hours. Please keep the police report ready.

{i['name']}"""
    return case('claim_update', c, ['motor_claim', 'submitted'],
                f"{i['short']} Claims <claims@{i['domain']}>",
                'Claim registered', body, at,
                ie('claim_update', i, policy_kind='motor', claim_status='submitted',
                   claim_amount_minor=claimed, currency='AED' if c == 'AE' else 'INR',
                   policy_last4=last4(pol)))


def t_c_info():
    i = pick_ins(country='IN', kind='health', takaful=False)
    d, at = recv('IN')
    pol = i['pol']()
    claimed = R.randint(20000, 250000) * 100
    body = f"""Dear Customer,

Policy no: {pol}
Claim amount: {inr(claimed, ms_in())}

We need a few more documents to process your claim:
1. Discharge summary signed by the treating doctor
2. Original pharmacy bills with prescriptions
3. Cancelled cheque with your name printed

Please upload them within 15 days, failing which the claim will be closed.

Claims Team
{i['name']}"""
    return case('claim_update', 'IN', ['info_requested'],
                f"{i['short']} <claims@{i['domain']}>",
                'Documents required for your claim', body, at,
                ie('claim_update', i, claim_status='info_requested',
                   claim_amount_minor=claimed, currency='INR', policy_last4=last4(pol)))


def t_c_approved():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, kind='health')
    d, at = recv(c)
    pol = i['pol']()
    appr = R.randint(400, 9000) * 100 if c == 'AE' else R.randint(8000, 140000) * 100
    amt = aed(appr, ms_ae()) if c == 'AE' else inr(appr, ms_in())
    body = f"""Good news! Your claim under policy {pol} has been approved for {amt}.

The payment will be processed to your registered bank account within 7 working days.

{i['name']}"""
    return case('claim_update', c, ['approved', 'short'],
                f"{i['short']} <claims@{i['domain']}>", 'Claim approved', body, at,
                ie('claim_update', i, claim_status='approved', claim_amount_minor=appr,
                   currency='AED' if c == 'AE' else 'INR', policy_last4=last4(pol)))


def t_c_caps_settled():
    i = pick_ins(country='IN', takaful=False, kind='health')
    d, at = recv('IN')
    pol = i['pol']()
    amt = R.randint(5000, 80000) * 100
    body = (f"CLAIM NO {dg(10)} UNDER POLICY {pol} SETTLED FOR {inr(amt, 'caps')} ON "
            f"{fdate(d - days(1), 'dmyd')}. AMOUNT CREDITED TO YOUR A/C. - {i['short'].upper()}")
    return case('claim_update', 'IN', ['all_caps', 'sms_style', 'settled'],
                f"{i['short']} <claims@{i['domain']}>", 'CLAIM SETTLED', body, at,
                ie('claim_update', i, claim_status='paid', claim_amount_minor=amt,
                   currency='INR', policy_last4=last4(pol)))


def t_c_takaful_two_cur():
    i = pick_ins(takaful=True, kind='health')
    d, at = recv('AE')
    pol = i['pol']()
    inv_inr = R.randint(20000, 120000) * 100
    paid = round(inv_inr / 22.7)
    body = f"""Dear Participant,

Your claim for treatment abroad has been paid.

Certificate: {pol}
Invoice amount: INR {ind_group(inv_inr // 100)}.00
Amount paid to you: AED {paid // 100:,}.{paid % 100:02d} (converted at the rate on the date of service)

The amount has been transferred to your UAE bank account.

Claims, {i['name']}"""
    return case('claim_update', 'AE', ['takaful', 'two_currencies', 'paid'],
                f"{i['short']} Claims <claims@{i['domain']}>",
                'Claim payment advice', body, at,
                ie('claim_update', i, claim_status='paid', claim_amount_minor=paid,
                   currency='AED', policy_last4=last4(pol)))


def t_c_deductions():
    i = pick_ins(country='IN', kind='health', takaful=False)
    d, at = recv('IN')
    pol = i['pol']()
    claimed = R.randint(30000, 200000) * 100
    ded = R.randint(1500, 15000) * 100
    ms = ms_in()
    body = f"""Claim settlement letter

Policy {pol}
Claimed amount      {inr(claimed, ms)}
Less: Non-payable items  {inr(ded, ms)}
Amount paid         {inr(claimed - ded, ms)}

Non-payable items include gloves, masks, admission kit and registration charges as per IRDAI guidelines.

{i['name']}"""
    return case('claim_update', 'IN', ['deductions', 'paid'],
                f"{i['short']} <claims@{i['domain']}>",
                'Claim settlement letter', body, at,
                ie('claim_update', i, claim_status='paid',
                   claim_amount_minor=claimed - ded, currency='INR',
                   policy_last4=last4(pol)))


# ----------------------------------------------------------- policy_ended

def t_e_surrender():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    pol = i['pol']()
    sv = R.randint(40000, 400000) * 100
    savings = R.random() < 0.6
    body = f"""Dear {person()},

As requested, your policy {pol}{' (savings plan)' if savings else ''} has been surrendered.

Surrender value paid: {inr(sv, ms_in())}
Credited to: A/c ending {dg(4)} on {fdate(d - days(1), ds())}

The policy stands terminated and no further benefits are payable under it. We are sorry to see you go.

{i['name']}"""
    return case('policy_ended', 'IN', ['surrender'] + (['savings'] if savings else []),
                f"{i['short']} <service@{i['domain']}>",
                'Surrender processed', body, at,
                ie('policy_ended', i, policy_kind='life_savings' if savings else None,
                   end_reason='surrendered', policy_last4=last4(pol)))


def t_e_cancel_motor():
    i = pick_ins(country='AE', kind='motor')
    d, at = recv('AE')
    pol = i['pol']()
    eff = d - days(R.randint(0, 6))
    refund = R.randint(100, 1500) * 100
    body = f"""Dear Customer,

Following the sale of your vehicle, your motor policy {pol} has been cancelled with effect from {fdate(eff, ds())}.

A pro-rata refund of {aed(refund, ms_ae())} will be credited to your card within 14 working days.

{i['name']}"""
    return case('policy_ended', 'AE', ['cancelled', 'refund'],
                f"{i['short']} <motor@{i['domain']}>", 'Policy cancellation confirmation',
                body, at,
                ie('policy_ended', i, policy_kind='motor', end_reason='cancelled',
                   policy_last4=last4(pol)))


def t_e_lapsed():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    pol = i['pol']()
    body = f"""Dear Policyholder,

Policy No. {pol}

As the premium was not received within the grace period, the above policy has lapsed and stands terminated. The revival period for this plan has also expired, so the policy cannot be revived. No benefit is payable.

{i['name']}"""
    return case('policy_ended', 'IN', ['lapsed', 'no_revival'],
                f"{i['short']} <service@{i['domain']}>", 'Policy status: lapsed', body, at,
                ie('policy_ended', i, end_reason='lapsed', policy_last4=last4(pol)))


def t_e_freelook():
    i = pick_ins(country='IN', takaful=False)
    d, at = recv('IN')
    pol = i['pol']()
    refund = R.randint(5000, 60000) * 100
    body = f"""Dear {person()},

We have received your request to return the policy within the free look period. Your policy {pol} has been cancelled from inception.

Refund of {inr(refund, ms_in())} (after deducting stamp duty and proportionate risk premium) will be paid within 7 days.

{i['name']}"""
    return case('policy_ended', 'IN', ['free_look', 'cancelled'],
                f"{i['short']} <service@{i['domain']}>", 'Free look cancellation', body, at,
                ie('policy_ended', i, end_reason='cancelled', policy_last4=last4(pol)))


def t_e_caps():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, takaful=False)
    d, at = recv(c)
    pol = i['pol']()
    body = f"YOUR POLICY {pol} IS CANCELLED AS PER YOUR REQUEST W.E.F. {fdate(d, 'dmyd')}. {i['name'].upper()}"
    return case('policy_ended', c, ['all_caps', 'sms_style', 'cancelled'],
                f"{i['short']} <noreply@{i['domain']}>", 'POLICY CANCELLED', body, at,
                ie('policy_ended', i, end_reason='cancelled', policy_last4=last4(pol)))


INS_POS = [
    (t_r_psu_motor, 3), (t_r_takaful_motor, 3), (t_r_lic_caps, 3),
    (t_r_broker_health, 3), (t_r_grace, 2), (t_r_lapse_revival, 3),
    (t_r_subject_only, 2), (t_r_alt_text, 2), (t_r_multi, 2),
    (t_r_home_legal, 2), (t_r_term_due, 2), (t_r_travel_annual, 2),
    (t_p_lic_receipt, 3), (t_p_uae_health, 3), (t_p_sms, 3), (t_p_caps_psu, 2),
    (t_p_nri_two_cur, 2), (t_p_broker_uae, 3), (t_p_attachment, 2),
    (t_p_takaful_contrib, 3), (t_p_nach, 3),
    (t_i_health_schedule, 3), (t_i_uae_motor_cert, 3), (t_i_renewed_schedule, 3),
    (t_i_travel_two_cur, 2), (t_i_term_welcome, 3), (t_i_bancassurance, 2),
    (t_i_short_signature, 3),
    (t_c_tpa_settled, 3), (t_c_uae_rejected, 3), (t_c_submitted_motor, 2),
    (t_c_info, 3), (t_c_approved, 3), (t_c_caps_settled, 2),
    (t_c_takaful_two_cur, 2), (t_c_deductions, 2),
    (t_e_surrender, 3), (t_e_cancel_motor, 3), (t_e_lapsed, 2),
    (t_e_freelook, 2), (t_e_caps, 1),
]


# ======================================================= insurance negatives

def neg(source, country, tags, frm, subject, body, at):
    return case(source, country, tags, frm, subject, body, at, None)


def n_renewal_not_held():
    c = R.choice(['IN', 'AE'])
    d, at = recv(c)
    if c == 'AE':
        broker = R.choice(['Yallacompare', 'InsuranceMarket.ae', 'Policybazaar.ae'])
        body = f"""Is your car insurance due for renewal?

Don't auto-renew and overpay. Compare quotes from 25+ insurers in under 2 minutes.

Comprehensive plans from AED {R.randint(7, 12)}99
Third party from AED {R.randint(3, 6)}50

Renew by {fdate(d + days(R.randint(10, 30)), 'dmony_sp')} and get a free car wash voucher.

[Get my quotes]

You are receiving this because you subscribed to {broker} offers. Unsubscribe."""
        return neg('neg_renewal_not_held', c, ['broker_marketing'],
                   f'{broker} <offers@{broker.lower().replace(".ae", "")}.ae>',
                   'Your car insurance renewal: don\'t overpay', body, at)
    i = pick_ins(country='IN', kind='health', takaful=False)
    body = f"""Dear {R.choice(FIRST)},

Renewal season is here! If your health insurance is due for renewal this month, switch to {i['short']} and keep your waiting period credit (portability).

Example: a family of four, sum insured Rs 10 lakh, renewal premium from Rs {R.randint(14, 22)},{R.randint(100, 999)} per year.

Port before your current policy's renewal date. Our advisor will help you move.

{i['name']}
{legal_tail_in()}"""
    return neg('neg_renewal_not_held', c, ['portability_marketing'],
               f"{i['short']} <offers@{i['domain']}>",
               'Renewing your health insurance? Port to us', body, at)


def n_vehicle_registration():
    c = R.choice(['AE', 'IN'])
    d, at = recv(c)
    exp = d + days(R.randint(10, 40))
    if c == 'AE':
        body = f"""Dear Customer,

The registration of your vehicle with plate number {R.choice(['Dubai', 'Sharjah'])} {al(1)} {dg(5)} will expire on {fdate(exp, ds())}.

To renew, please make sure your vehicle has passed the technical inspection and has valid insurance, and that all fines are paid. Renewal fee: AED {R.choice(['400', '450', '520'])}.

Roads and Transport Authority"""
        return neg('neg_vehicle_registration', c, ['government'],
                   'RTA <noreply@rta.ae>', 'Vehicle registration renewal reminder', body, at)
    body = f"""Your Pollution Under Control (PUC) certificate for vehicle {R.choice(['MH', 'KA'])}-{R.randint(1, 50):02d}-{al(2)}-{dg(4)} expires on {fdate(exp, ds())}. Driving without valid PUC and insurance attracts a fine of Rs 10,000. Visit the nearest testing centre. - Parivahan"""
    return neg('neg_vehicle_registration', c, ['government', 'sms_style'],
               'Parivahan <noreply@parivahan.gov.in>', 'PUC expiry reminder', body, at)


def n_newsletter_sample():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, takaful=False)
    d, at = recv(c)
    if c == 'IN':
        body = f"""{i['short']} Monthly | December {d.year}

1. Why buy term cover in your 30s
Meet Ravi (35). He pays {inr(R.randint(900, 1500) * 100, 'sym')} a month for a cover of Rs 1 crore till age 65. If he waited until 45, the same cover would cost him {inr(R.randint(2500, 3500) * 100, 'sym')} a month.

2. Claims we settled this year
We settled 98.6% of claims, including a claim of Rs 42,00,000 paid within 6 days on 03/11/{d.year}.

3. Policy number fraud alert
We never ask for your policy number and OTP over the phone.

{i['name']}
{legal_tail_in()}"""
    else:
        body = f"""{i['short']} Newsletter - Winter edition

Travel season tips: a week in Europe for a family of four costs around AED {R.randint(180, 320)} to insure. Annual multi-trip plans start at AED {R.randint(390, 690)}.

Home insurance myth buster: contents cover of AED 100,000 can cost less than AED 1 a day.

Renew early: customers who renewed before {fdate(d + days(20), 'dmony_sp')} saved up to 15%.

{i['name']}"""
    return neg('neg_newsletter_sample', c, ['newsletter', 'sample_amounts'],
               f"{i['short']} <newsletter@{i['domain']}>",
               f"{i['short']} newsletter: December", body, at)


def n_broker_quote():
    c = R.choice(['IN', 'AE'])
    d, at = recv(c)
    if c == 'IN':
        i = pick_ins(country='IN', kind='life')
        body = f"""Hi {R.choice(FIRST)},

Here is the term insurance quote you asked for.

Insurer: {i['name']}
Cover: Rs 1 Crore till age 60
Premium: {inr(R.randint(9000, 19000) * 100, 'sym')}/year (incl. GST)
Quote reference: Q{dg(9)}
Valid till: {fdate(d + days(7), 'dmy')}

Prices go up after your birthday. Buy now to lock in this price.

Policybazaar Insurance Brokers Pvt. Ltd."""
        return neg('neg_broker_quote', c, ['quote'],
                   'Policybazaar <quotes@policybazaar.com>', 'Your term insurance quote', body, at)
    rows = []
    for _ in range(3):
        i = pick_ins(country='AE', kind='motor')
        rows.append(f"{i['name']:<45} Comprehensive  AED {R.randint(1100, 3900):,}.00  Excess AED {R.choice([250, 350, 500])}")
    body = f"""Your motor quotes are ready (ref QT-{dg(6)})

{chr(10).join(rows)}

Prices are valid for 7 days and subject to the insurer's approval. Choose a plan to continue.

Yallacompare"""
    return neg('neg_broker_quote', c, ['quote', 'comparison_table'],
               'Yallacompare <quotes@yallacompare.ae>', 'Your car insurance quotes', body, at)


def n_payment_link():
    c = R.choice(['IN', 'AE'])
    d, at = recv(c)
    i = pick_ins(country=c, takaful=False)
    amt = inr(R.randint(5000, 30000) * 100, 'sym') if c == 'IN' else aed(R.randint(800, 3000) * 100, 'aed')
    body = f"""You're one step away!

You left your {i['short']} policy purchase unfinished. Your quote is saved.

Premium: {amt}
Proposal ref: PR{dg(8)}

Complete payment within 24 hours using the secure link below, or the quote will expire and the price may change.

[Pay now]

{i['name']}"""
    return neg('neg_payment_link', c, ['abandoned_cart'],
               f"{i['short']} <buy@{i['domain']}>", 'Complete your purchase', body, at)


def n_card_insurance_addon():
    c = R.choice(['IN', 'AE'])
    d, at = recv(c)
    if c == 'AE':
        bank = R.choice(['Emirates NBD', 'Mashreq', 'ADCB', 'FAB', 'RAKBANK'])
        body = f"""Protect your credit card balance with Credit Shield Plus.

If something unexpected happens, Credit Shield Plus pays off your outstanding card balance up to AED 200,000. Cost: just 0.89% of your monthly statement balance.

Card ending {dg(4)}. Activate by replying YES. Cover is underwritten by a licensed insurer. Terms apply.

{bank}"""
        return neg('neg_card_insurance_addon', c, ['card_offer'],
                   f"{bank} <offers@{bank.lower().replace(' ', '')}.com>",
                   'Protect your card balance', body, at)
    bank = R.choice(['HDFC Bank', 'SBI Card', 'Axis Bank', 'Kotak'])
    body = f"""Dear Cardholder,

Lost your wallet? Get Card Protection Plan for just Rs 1,499 per year: block all cards with one call, emergency cash up to Rs 50,000 and fraud cover up to Rs 3,00,000.

Your card XXXX {dg(4)} is eligible. Offer valid till {fdate(d + days(15), 'dmy')}.

{bank}"""
    return neg('neg_card_insurance_addon', c, ['card_offer'],
               f"{bank} <offers@{bank.lower().replace(' ', '')}.in>",
               'Card Protection Plan at Rs 1,499', body, at)


def n_loan_emi():
    c = R.choice(['IN', 'AE'])
    d, at = recv(c)
    due = d + days(R.randint(3, 20))
    if c == 'IN':
        emi = R.randint(8000, 60000) * 100
        body = f"""Dear Customer,

EMI of {inr(emi, ms_in())} for your Home Loan account {dg(12)} is due on {fdate(due, ds())}.

EMI break-up: Principal {inr(emi * 3 // 10, 'rs')}, Interest {inr(emi - emi * 3 // 10, 'rs')}.
Your loan is protected by a group credit life cover; the single premium was added to your loan at disbursal.

Please keep sufficient balance in your account.

{R.choice(['Canara Bank', 'LIC Housing Finance', 'Bank of Baroda', 'PNB Housing Finance'])}"""
    else:
        emi = R.randint(1500, 9000) * 100
        body = f"""Reminder: your personal loan instalment of {aed(emi, ms_ae())} is due on {fdate(due, ds())}.

The instalment includes a life insurance charge of AED {R.randint(20, 90)}.00 for loan protection.

{R.choice(['Dubai Islamic Bank', 'Emirates NBD', 'ADCB'])}"""
    return neg('neg_loan_emi', c, ['loan'],
               'Loans <loans@bankalerts.example>', 'Instalment due reminder', body, at)


def n_otp():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c)
    d, at = recv(c)
    body = f"{dz(6)} is your OTP to log in to {i['short']} customer portal for policy {mask(i['pol']())}. Valid for 10 minutes. Do not share it with anyone."
    return neg('neg_otp', c, ['otp', 'sms_style'],
               f"{i['short']} <otp@{i['domain']}>", 'Your OTP', body, at)


def n_insurer_dividend():
    d, at = recv('IN')
    co = R.choice([('Life Insurance Corporation of India', 'LICI'),
                   ('The New India Assurance Company Limited', 'NIACL'),
                   ('ICICI Lombard General Insurance Company Limited', 'ICICIGI'),
                   ('Star Health and Allied Insurance Company Limited', 'STARHEALTH')])
    sh = R.randint(10, 400)
    dps = R.choice([3, 6, 10, 12])
    body = f"""Dividend credit intimation

Company: {co[0]} ({co[1]})
Folio / DP ID-Client ID: IN30{dg(10)}
No. of shares: {sh}
Dividend per share: Rs {dps}.00
Gross dividend: {inr(sh * dps * 100, 'rs')}
TDS: {inr(sh * dps * 10, 'rs')}
Net amount credited: {inr(sh * dps * 90, 'rs')}
Payment date: {fdate(d - days(1), 'dmy')}

KFin Technologies Limited, Registrar and Share Transfer Agent"""
    return neg('neg_insurer_dividend', 'IN', ['dividend', 'insurer_name'],
               'KFintech <einward@kfintech.com>', f'Dividend credited - {co[1]}', body, at)


def n_agm():
    d, at = recv('IN')
    i = pick_ins(country='IN', names=['ICICI Lombard', 'New India Assurance', 'Star Health'])
    body = f"""NOTICE is hereby given that the Annual General Meeting of the members of {i['name']} will be held on {fdate(d + days(25), 'long')} at 11:00 a.m. through video conferencing.

Ordinary business: to receive the audited financial statements, to declare a final dividend of Rs 5.50 per equity share, and to appoint a director in place of one retiring by rotation.

E-voting opens on {fdate(d + days(20), 'dmy')}. Your EVEN is {dg(6)}.

Company Secretary"""
    return neg('neg_agm', 'IN', ['shareholder'],
               f"{i['short']} Investor Relations <investors@{i['domain']}>",
               'Notice of Annual General Meeting', body, at)


def n_airline_claim():
    d, at = recv('AE')
    body = f"""Dear Mr/Ms {R.choice(LAST)},

Your delayed baggage claim reference DXB{al(2)}{dg(5)} has been approved. We will pay compensation of AED {R.randint(2, 9)}00.00 for essential purchases to your card within 10 days.

We apologise for the inconvenience.

Baggage Services, {R.choice(['Emirates', 'flydubai', 'Etihad Airways', 'Air Arabia'])}"""
    return neg('neg_airline_claim', 'AE', ['airline', 'claim_word'],
               'Baggage Services <baggage@airline.example>', 'Your baggage claim', body, at)


def n_hospital_bill():
    c = R.choice(['AE', 'IN'])
    d, at = recv(c)
    i = pick_ins(country=c, kind='health')
    if c == 'AE':
        tot = R.randint(300, 2500) * 100
        ins_part = tot * 8 // 10
        body = f"""Invoice INV-{dg(7)}
Date: {fdate(d, 'dmy')}
Patient: {person()}
Insurance: {i['name']} (card no. {dg(10)})

Consultation and lab tests      {aed(tot, 'aed')}
Covered by insurance (80%)      {aed(ins_part, 'aed')}
Patient share (20%)             {aed(tot - ins_part, 'aed')}

Paid by card. Thank you for choosing {R.choice(['Aster Clinic', 'Mediclinic', 'NMC Royal', 'Medcare'])}."""
    else:
        tot = R.randint(3000, 90000) * 100
        body = f"""Final Bill

Patient: {person()}   IP No: {dg(7)}
Payer: {i['name']} (cashless)
Total bill amount: {inr(tot, 'rs')}
Approved by TPA: {inr(tot - 50000, 'rs')}
Amount payable by patient: Rs. 500.00

Thank you. Get well soon.
{R.choice(['Apollo Hospitals', 'Manipal Hospital', 'Fortis Hospital', 'KIMS'])}"""
    return neg('neg_hospital_bill', c, ['hospital', 'insurer_named'],
               'Billing <billing@hospital.example>', 'Your invoice', body, at)


def n_warranty():
    c = R.choice(['AE', 'IN'])
    d, at = recv(c)
    if c == 'AE':
        body = f"""Thank you for your purchase!

Order {dg(9)}: iPhone 16 Pro, 256 GB
Extended warranty (2 years) protection plan: AED 349.00
Plan starts: {fdate(d, 'dmy')}
Plan number: EW{dg(8)}

Sharaf DG"""
    else:
        body = f"""Your Zip Care plan is active.

Product: LG 1.5 Ton Split AC
Plan: Extended warranty, 3 years
Plan amount: Rs 2,799
Plan ID: ZC{dg(9)}
Valid from {fdate(d, 'dmy')} to {fdate(d.replace(year=d.year + 3), 'dmy')}

Croma"""
    return neg('neg_warranty', c, ['retail', 'protection_plan'],
               'Orders <orders@retailer.example>', 'Your protection plan is active', body, at)


def n_rental_cdw():
    d, at = recv('AE')
    body = f"""Booking confirmed: {R.choice(['Nissan Sunny', 'Kia Pegas', 'Toyota Yaris'])}

Pick-up: Dubai Airport T3, {fdate(d + days(5), 'dmony_sp')} 10:00
Return: {fdate(d + days(9), 'dmony_sp')} 10:00
Rental: AED {R.randint(280, 600)}.00
Full insurance (collision damage waiver): AED {R.randint(30, 60)}.00 per day
Security deposit held on card: AED 1,500.00

Booking ref: {al(3)}{dg(6)}"""
    return neg('neg_rental_cdw', 'AE', ['car_rental'],
               'Car Rental <bookings@rental.example>', 'Booking confirmation', body, at)


def n_telecom_device():
    c = R.choice(['AE', 'IN'])
    d, at = recv(c)
    if c == 'AE':
        body = f"Protect your new phone against accidental damage and theft for AED 25/month. Reply 1 to add Device Protect to your {R.choice(['du', 'e&'])} postpaid plan. T&Cs apply."
    else:
        body = f"Get mobile screen protection for Rs 99/month with your Jio plan. Covers accidental damage up to Rs 25,000. Reply YES to activate. T&C apply."
    return neg('neg_telecom_device', c, ['telecom', 'sms_style'],
               'Offers <offers@telecom.example>', 'Protect your phone', body, at)


def n_proposal_pending():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    body = f"""Dear {person()},

Thank you for choosing {i['short']}. Your proposal no. {dg(9)} for a sum assured of Rs 1,00,00,000 is under process.

Pending requirements:
- Medical examination (home visit scheduled on {fdate(d + days(3), 'dmy')})
- Income proof

Your policy will be issued once the underwriting decision is made. Premium deposited: Rs {R.randint(12, 25)},{R.randint(100, 999)}.

{i['name']}"""
    return neg('neg_proposal_pending', 'IN', ['proposal'],
               f"{i['short']} <newbusiness@{i['domain']}>", 'Proposal status update', body, at)


def n_recruit():
    c = R.choice(['IN', 'AE'])
    d, at = recv(c)
    body = f"""Become a {R.choice(['LIC agent', 'POSP insurance advisor', 'Financial Advisor with a top insurer'])}!

Earn commission of up to 35% on first year premium. Free training, flexible hours. A policy with annual premium of {'Rs 50,000' if c == 'IN' else 'AED 5,000'} earns you up to {'Rs 17,500' if c == 'IN' else 'AED 1,750'}.

Apply before {fdate(d + days(14), 'dmy')}."""
    return neg('neg_recruit', c, ['jobs'],
               'Careers <careers@insurejobs.example>', 'Earn as an insurance advisor', body, at)


def n_event():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, takaful=False)
    d, at = recv(c)
    body = f"""You're invited: Money Matters Webinar

Topic: How much health cover does your family need?
Date: {fdate(d + days(R.randint(5, 20)), 'long')}, 7 pm
Speaker: {person()}, Head of Products, {i['short']}

We'll walk through sample policies, premiums and claims. Free to attend.

[Register]"""
    return neg('neg_event', c, ['webinar'],
               f"{i['short']} Events <events@{i['domain']}>", 'Webinar invite', body, at)


def n_network():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, kind='health')
    d, at = recv(c)
    body = f"""Network update for {i['short']} members

From {fdate(d + days(10), 'dmy')}, the following hospitals join our cashless network:
- {R.choice(['Zulekha Hospital', 'Prime Hospital', 'Ruby Hall Clinic', 'Narayana Health'])}
- {R.choice(['Saudi German Hospital', 'Thumbay Hospital', 'Max Healthcare', 'Kokilaben Hospital'])}

The following leave the network: {R.choice(['Al Zahra Clinic', 'City Care Clinic', 'Lotus Nursing Home'])}.

Show your health card at reception.

{i['name']}"""
    return neg('neg_network', c, ['network'],
               f"{i['short']} <members@{i['domain']}>", 'Network hospital update', body, at)


def n_explainer():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, takaful=False)
    d, at = recv(c)
    body = f"""Insurance made simple: what is co-payment?

A co-payment is the share of a claim you pay yourself. Say your bill is {'Rs 1,00,000' if c == 'IN' else 'AED 10,000'} and your policy has a 20% co-pay: you pay {'Rs 20,000' if c == 'IN' else 'AED 2,000'} and the insurer pays the rest.

Next week: deductibles versus co-payment.

{i['name']}"""
    return neg('neg_explainer', c, ['education'],
               f"{i['short']} <learn@{i['domain']}>", 'What is co-payment?', body, at)


def n_card_statement():
    c = R.choice(['IN', 'AE'])
    d, at = recv(c)
    i = pick_ins(country=c, takaful=False)
    if c == 'IN':
        rows = [f"{fdate(d - days(20), 'dmy')}  SWIGGY BANGALORE            Rs 643.00",
                f"{fdate(d - days(15), 'dmy')}  {i['short'].upper()} PREMIUM       Rs {R.randint(5, 30)},{R.randint(100, 999)}.00",
                f"{fdate(d - days(9), 'dmy')}  AMAZON PAY INDIA            Rs 2,199.00"]
        body = "Credit card statement\n\nStatement date: " + fdate(d, 'dmy') + \
            f"\nTotal amount due: Rs {R.randint(30, 90)},{R.randint(100, 999)}.00\nPayment due date: {fdate(d + days(18), 'dmy')}\n\n" + \
            '\n'.join(rows) + '\n\nCard ending ' + dg(4)
    else:
        rows = [f"{fdate(d - days(20), 'dmy')}  CARREFOUR MOE              AED 412.50",
                f"{fdate(d - days(12), 'dmy')}  {i['short'].upper()} INSURANCE    AED {R.randint(800, 3000)}.00",
                f"{fdate(d - days(4), 'dmy')}  DEWA BILL PAYMENT          AED 655.10"]
        body = "Your credit card statement is ready\n\nStatement date: " + fdate(d, 'dmy') + \
            f"\nTotal due: AED {R.randint(3, 9)},{R.randint(100, 999)}.00\nMinimum due: AED 250.00\nDue date: {fdate(d + days(20), 'dmy')}\n\n" + \
            '\n'.join(rows)
    return neg('neg_card_statement', c, ['statement', 'insurer_merchant'],
               'Card Statements <estatement@bank.example>', 'Your card statement', body, at)


def n_tax80d_ad():
    i = pick_ins(country='IN', kind='health', takaful=False)
    d, at = recv('IN')
    body = f"""Save up to Rs 75,000 in tax this year!

Under Section 80D you can claim a deduction of up to Rs 25,000 for health insurance premium for yourself and family, and up to Rs 50,000 more for senior citizen parents.

Buy before 31 March and save. Plans from Rs 19 a day.

{i['name']}"""
    return neg('neg_tax80d_ad', 'IN', ['tax_ad'],
               f"{i['short']} <offers@{i['domain']}>", 'Save tax with health insurance', body, at)


def n_kyc():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c)
    d, at = recv(c)
    body = f"""Action needed: update your KYC

Dear Customer, as per regulatory guidelines, please update your KYC details (Emirates ID / PAN and address proof) for policy {mask(i['pol']())} by {fdate(d + days(30), 'dmy')}. Claims and renewals may be delayed if KYC is incomplete.

{i['name']}"""
    return neg('neg_kyc', c, ['kyc'],
               f"{i['short']} <kyc@{i['domain']}>", 'Update your KYC', body, at)


def n_survey():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c)
    d, at = recv(c)
    body = f"""How did we do?

You recently spoke to our team about your policy. On a scale of 0 to 10, how likely are you to recommend {i['short']} to a friend?

[0] [1] [2] [3] [4] [5] [6] [7] [8] [9] [10]

{i['name']}"""
    return neg('neg_survey', c, ['survey'],
               f"{i['short']} <feedback@{i['domain']}>", 'Tell us about your experience', body, at)


def n_exam():
    d, at = recv('IN')
    body = f"""Licentiate examination - fee receipt

Candidate: {person()}
Membership no: {dg(7)}
Exam: IC-01 Principles of Insurance
Exam date: {fdate(d + days(40), 'dmy')}
Fee paid: Rs 1,180.00 (incl. GST)

Insurance Institute of India"""
    return neg('neg_exam', 'IN', ['exam_fee'],
               'III <exams@insuranceinstituteofindia.com>', 'Exam fee receipt', body, at)


def n_regulator():
    d, at = recv('IN')
    body = f"""Bima Bharosa: unclaimed amounts

Policyholders can check unclaimed amounts of Rs 1,000 and above on their insurer's website using policy number, PAN and date of birth. Amounts unclaimed for more than 10 years are transferred to the Senior Citizens' Welfare Fund.

Insurance Regulatory and Development Authority of India"""
    return neg('neg_regulator', 'IN', ['regulator'],
               'IRDAI <noreply@irdai.gov.in>', 'Check unclaimed amounts', body, at)


def n_travel_upsell():
    d, at = recv('AE')
    body = f"""Your booking {al(6)} is confirmed.

Dubai (DXB) to {R.choice(['Kochi (COK)', 'London (LHR)', 'Colombo (CMB)'])}, {fdate(d + days(20), 'dmony_sp')}

Fare paid: AED {R.randint(900, 3500)}.00

Travel with peace of mind: add travel insurance for just AED 39 per person. Covers medical expenses up to USD 50,000 and trip cancellation. [Add insurance]"""
    return neg('neg_travel_upsell', 'AE', ['airline', 'upsell'],
               'Bookings <bookings@airline.example>', 'Booking confirmed', body, at)


def n_referral():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, takaful=False)
    d, at = recv(c)
    body = f"""{R.choice(FIRST)} thinks you'd like {i['short']}.

Your friend just bought a policy and wants you protected too. Buy any policy before {fdate(d + days(30), 'dmy')} and you both get a {'Rs 500 Amazon voucher' if c == 'IN' else 'AED 100 Noon voucher'}.

{i['name']}"""
    return neg('neg_referral', c, ['referral'],
               f"{i['short']} <refer@{i['domain']}>", 'Your friend referred you', body, at)


def n_ulip_nav():
    i = pick_ins(country='IN', kind='life')
    d, at = recv('IN')
    body = f"""Fund performance update - November {d.year}

Fund                     NAV (Rs)   1 yr return
Equity Growth Fund II    {R.randint(40, 90)}.{dz(4)}   {R.randint(8, 22)}.{dz(1)}%
Balanced Fund            {R.randint(25, 45)}.{dz(4)}   {R.randint(6, 12)}.{dz(1)}%
Bond Fund                {R.randint(20, 35)}.{dz(4)}   {R.randint(5, 8)}.{dz(1)}%

Illustration: Rs 1,00,000 invested in Equity Growth Fund II five years ago would be worth Rs 1,{R.randint(60, 99)},{R.randint(100, 999)} today.

Past performance is not indicative of future returns. {i['name']}"""
    return neg('neg_ulip_nav', 'IN', ['fund_nav', 'illustration'],
               f"{i['short']} Funds <funds@{i['domain']}>", 'Fund performance update', body, at)


def n_wellness():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, kind='health')
    d, at = recv(c)
    body = f"""You earned {R.randint(2, 9)}00 wellness points this month!

Steps: {R.randint(150, 320)},{dz(3)}
Active days: {R.randint(10, 28)}

Points can be used for up to 30% off your next renewal premium. Keep going!

{i['name']} Wellness"""
    return neg('neg_wellness', c, ['wellness'],
               f"{i['short']} Wellness <wellness@{i['domain']}>", 'Your wellness points', body, at)


def n_claim_guide():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, kind='motor')
    d, at = recv(c)
    body = f"""How to file a motor claim in 4 steps

1. Report the accident to the police and get a report.
2. Call us on our 24/7 line with your policy number.
3. Take your car to an approved garage for a survey.
4. Track your claim in the app.

Typical claims of up to {'Rs 50,000' if c == 'IN' else 'AED 5,000'} are approved within 3 days.

{i['name']}"""
    return neg('neg_claim_guide', c, ['education', 'claim_word'],
               f"{i['short']} <help@{i['domain']}>", 'How to file a claim', body, at)


def n_premium_calculator():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c, takaful=False)
    d, at = recv(c)
    amt = inr(R.randint(6000, 30000) * 100, 'rs') if c == 'IN' else aed(R.randint(600, 4000) * 100, 'aed')
    body = f"""Your premium estimate

Age: {R.randint(25, 55)}  City: {'Bengaluru' if c == 'IN' else 'Dubai'}  Cover: {'Rs 10 lakh' if c == 'IN' else 'AED 150,000'}
Estimated annual premium: {amt}

This is an indicative estimate from our online calculator and not an offer of insurance. Final premium depends on underwriting.

{i['name']}"""
    return neg('neg_premium_calculator', c, ['calculator'],
               f"{i['short']} <calculator@{i['domain']}>", 'Your premium estimate', body, at)


def n_lead():
    c = R.choice(['IN', 'AE'])
    i = pick_ins(country=c)
    d, at = recv(c)
    body = f"""Thanks for your interest in {i['short']}!

One of our advisors will call you within 24 hours to understand your needs and suggest the right plan. Reference: LD{dg(8)}.

{i['name']}"""
    return neg('neg_lead', c, ['lead'],
               f"{i['short']} <sales@{i['domain']}>", 'We received your request', body, at)


def n_bank_offer_assurance():
    c = R.choice(['IN', 'AE'])
    d, at = recv(c)
    if c == 'IN':
        bank = R.choice(['Bank of Baroda', 'Union Bank of India', 'Federal Bank'])
        body = f"""Pre-approved for you: Term cover of Rs 50 lakh for just Rs 499 a month. No medical tests. Insurance partner: {pick_ins(country='IN', kind='life')['name']}. Offer valid till {fdate(d + days(20), 'dmy')}. {bank}"""
    else:
        bank = R.choice(['ADCB', 'Emirates NBD', 'Mashreq'])
        body = f"""Exclusive for our customers: life cover of AED 500,000 from AED 60 per month, issued by {pick_ins(country='AE', takaful=False)['name']}. Apply in 5 minutes on the app. {bank}"""
    return neg('neg_bank_offer_assurance', c, ['bancassurance_offer'],
               f'{bank} <offers@bank.example>', 'Pre-approved life cover', body, at)


INS_NEG = [
    (n_renewal_not_held, 3), (n_vehicle_registration, 2), (n_newsletter_sample, 3),
    (n_broker_quote, 4), (n_payment_link, 2), (n_card_insurance_addon, 3),
    (n_loan_emi, 3), (n_otp, 2), (n_insurer_dividend, 2), (n_agm, 1),
    (n_airline_claim, 2), (n_hospital_bill, 2), (n_warranty, 2), (n_rental_cdw, 2),
    (n_telecom_device, 2), (n_proposal_pending, 2), (n_recruit, 2), (n_event, 2),
    (n_network, 2), (n_explainer, 2), (n_card_statement, 2), (n_tax80d_ad, 2),
    (n_kyc, 2), (n_survey, 2), (n_exam, 1), (n_regulator, 1), (n_travel_upsell, 2),
    (n_referral, 2), (n_ulip_nav, 2), (n_wellness, 2), (n_claim_guide, 1),
    (n_premium_calculator, 2), (n_lead, 2), (n_bank_offer_assurance, 2),
]


# ======================================================= deposits

def _bank(name, aliases, short, domain, country, typ, acct, islamic=False):
    return dict(name=name, aliases=aliases, short=short, domain=domain,
                country=country, typ=typ, acct=acct, islamic=islamic)


BANKS = [
    # India, public sector
    _bank('State Bank of India', ['state bank of india', 'sbi'], 'SBI', 'sbi.co.in', 'IN', 'psu', lambda: dg(11)),
    _bank('Punjab National Bank', ['punjab national bank', 'pnb'], 'PNB', 'pnb.bank.in', 'IN', 'psu', lambda: dg(16)),
    _bank('Bank of Baroda', ['bank of baroda'], 'Bank of Baroda', 'bankofbaroda.co.in', 'IN', 'psu', lambda: dg(14)),
    _bank('Canara Bank', ['canara bank', 'canara'], 'Canara Bank', 'canarabank.com', 'IN', 'psu', lambda: dg(15)),
    _bank('Union Bank of India', ['union bank of india', 'union bank'], 'Union Bank', 'unionbankofindia.co.in', 'IN', 'psu', lambda: dg(15)),
    _bank('Indian Bank', ['indian bank'], 'Indian Bank', 'indianbank.in', 'IN', 'psu', lambda: dg(10)),
    _bank('Central Bank of India', ['central bank of india'], 'Central Bank', 'centralbank.bank.in', 'IN', 'psu', lambda: dg(10)),
    _bank('Indian Overseas Bank', ['indian overseas bank', 'iob'], 'IOB', 'iob.in', 'IN', 'psu', lambda: dg(15)),
    _bank('UCO Bank', ['uco bank', 'uco'], 'UCO Bank', 'ucobank.com', 'IN', 'psu', lambda: dg(14)),
    _bank('Bank of Maharashtra', ['bank of maharashtra'], 'Bank of Maharashtra', 'bankofmaharashtra.in', 'IN', 'psu', lambda: dg(11)),
    _bank('Punjab & Sind Bank', ['punjab & sind bank', 'punjab and sind bank'], 'Punjab & Sind Bank', 'punjabandsindbank.co.in', 'IN', 'psu', lambda: dg(14)),
    # small finance banks
    _bank('AU Small Finance Bank', ['au small finance bank', 'au small finance', 'au bank'], 'AU Bank', 'aubank.in', 'IN', 'sfb', lambda: dg(16)),
    _bank('Equitas Small Finance Bank', ['equitas'], 'Equitas', 'equitasbank.com', 'IN', 'sfb', lambda: dg(12)),
    _bank('Ujjivan Small Finance Bank', ['ujjivan'], 'Ujjivan', 'ujjivansfb.in', 'IN', 'sfb', lambda: dg(13)),
    _bank('Jana Small Finance Bank', ['jana small finance', 'jana'], 'Jana Bank', 'janabank.com', 'IN', 'sfb', lambda: dg(14)),
    _bank('Suryoday Small Finance Bank', ['suryoday'], 'Suryoday', 'suryodaybank.com', 'IN', 'sfb', lambda: dg(12)),
    _bank('ESAF Small Finance Bank', ['esaf'], 'ESAF Bank', 'esafbank.com', 'IN', 'sfb', lambda: dg(14)),
    _bank('Utkarsh Small Finance Bank', ['utkarsh'], 'Utkarsh', 'utkarsh.bank', 'IN', 'sfb', lambda: dg(13)),
    _bank('Unity Small Finance Bank', ['unity small finance', 'unity bank'], 'Unity Bank', 'theunitybank.com', 'IN', 'sfb', lambda: dg(12)),
    _bank('Shivalik Small Finance Bank', ['shivalik'], 'Shivalik', 'shivalikbank.com', 'IN', 'sfb', lambda: dg(12)),
    # co-operative banks
    _bank('Saraswat Co-operative Bank Ltd.', ['saraswat'], 'Saraswat Bank', 'saraswatbank.com', 'IN', 'coop', lambda: dg(15)),
    _bank('The Cosmos Co-operative Bank Ltd.', ['cosmos'], 'Cosmos Bank', 'cosmosbank.com', 'IN', 'coop', lambda: dg(15)),
    _bank('TJSB Sahakari Bank Ltd.', ['tjsb'], 'TJSB', 'tjsbbank.co.in', 'IN', 'coop', lambda: dg(15)),
    _bank('NKGSB Co-operative Bank Ltd.', ['nkgsb'], 'NKGSB Bank', 'nkgsb-bank.com', 'IN', 'coop', lambda: dg(15)),
    _bank('The Kalupur Commercial Co-operative Bank Ltd.', ['kalupur'], 'Kalupur Bank', 'kalupurbank.com', 'IN', 'coop', lambda: dg(14)),
    _bank('SVC Co-operative Bank Ltd.', ['svc co-operative', 'svc bank', 'svc'], 'SVC Bank', 'svcbank.com', 'IN', 'coop', lambda: dg(15)),
    _bank('Abhyudaya Co-operative Bank Ltd.', ['abhyudaya'], 'Abhyudaya Bank', 'abhyudayabank.co.in', 'IN', 'coop', lambda: dg(15)),
    _bank('The Mehsana Urban Co-operative Bank Ltd.', ['mehsana urban'], 'Mehsana Urban Bank', 'mucbank.com', 'IN', 'coop', lambda: dg(14)),
    # private regional
    _bank('The Federal Bank Ltd.', ['federal bank'], 'Federal Bank', 'federalbank.co.in', 'IN', 'pvt', lambda: dg(14)),
    _bank('The South Indian Bank Ltd.', ['south indian bank'], 'South Indian Bank', 'southindianbank.com', 'IN', 'pvt', lambda: dg(16)),
    _bank('Karur Vysya Bank', ['karur vysya', 'kvb'], 'KVB', 'kvb.co.in', 'IN', 'pvt', lambda: dg(16)),
    _bank('City Union Bank', ['city union bank', 'cub'], 'City Union Bank', 'cityunionbank.com', 'IN', 'pvt', lambda: dg(15)),
    _bank('Karnataka Bank', ['karnataka bank'], 'Karnataka Bank', 'karnatakabank.com', 'IN', 'pvt', lambda: dg(16)),
    _bank('Tamilnad Mercantile Bank', ['tamilnad mercantile', 'tmb'], 'TMB', 'tmb.in', 'IN', 'pvt', lambda: dg(15)),
    _bank('CSB Bank', ['csb bank', 'csb'], 'CSB Bank', 'csb.co.in', 'IN', 'pvt', lambda: dg(15)),
    _bank('Dhanlaxmi Bank', ['dhanlaxmi'], 'Dhanlaxmi Bank', 'dhanbank.com', 'IN', 'pvt', lambda: dg(15)),
    _bank('DCB Bank', ['dcb bank', 'dcb'], 'DCB Bank', 'dcbbank.com', 'IN', 'pvt', lambda: dg(14)),
    _bank('The Jammu & Kashmir Bank Ltd.', ['jammu & kashmir bank', 'j&k bank', 'jammu and kashmir bank'], 'J&K Bank', 'jkbank.com', 'IN', 'pvt', lambda: dg(16)),
    # India, deposit taking companies
    _bank('Bajaj Finance Limited', ['bajaj finance'], 'Bajaj Finance', 'bajajfinserv.in', 'IN', 'nbfc', lambda: dg(10)),
    _bank('Shriram Finance Limited', ['shriram finance', 'shriram'], 'Shriram Finance', 'shriramfinance.in', 'IN', 'nbfc', lambda: dg(11)),
    _bank('Mahindra & Mahindra Financial Services Ltd.', ['mahindra & mahindra financial', 'mahindra finance'], 'Mahindra Finance', 'mahindrafinance.com', 'IN', 'nbfc', lambda: dg(10)),
    _bank('PNB Housing Finance Limited', ['pnb housing'], 'PNB Housing', 'pnbhousing.com', 'IN', 'nbfc', lambda: dg(10)),
    _bank('LIC Housing Finance Limited', ['lic housing'], 'LIC HFL', 'lichousing.com', 'IN', 'nbfc', lambda: dg(10)),
    _bank('Sundaram Finance Limited', ['sundaram finance'], 'Sundaram Finance', 'sundaramfinance.in', 'IN', 'nbfc', lambda: dg(9)),
    # UAE conventional
    _bank('Emirates NBD', ['emirates nbd', 'enbd'], 'Emirates NBD', 'emiratesnbd.com', 'AE', 'uae', lambda: dg(13)),
    _bank('Abu Dhabi Commercial Bank', ['abu dhabi commercial bank', 'adcb'], 'ADCB', 'adcb.com', 'AE', 'uae', lambda: dg(13)),
    _bank('First Abu Dhabi Bank', ['first abu dhabi bank', 'fab'], 'FAB', 'bankfab.com', 'AE', 'uae', lambda: dg(14)),
    _bank('Mashreq', ['mashreq'], 'Mashreq', 'mashreq.com', 'AE', 'uae', lambda: dg(12)),
    _bank('RAKBANK', ['rakbank', 'rak bank', 'national bank of ras al khaimah'], 'RAKBANK', 'rakbank.ae', 'AE', 'uae', lambda: dg(13)),
    _bank('Commercial Bank of Dubai', ['commercial bank of dubai', 'cbd'], 'CBD', 'cbd.ae', 'AE', 'uae', lambda: dg(12)),
    _bank('National Bank of Fujairah', ['national bank of fujairah', 'nbf'], 'NBF', 'nbf.ae', 'AE', 'uae', lambda: dg(12)),
    _bank('United Arab Bank', ['united arab bank', 'uab'], 'UAB', 'uab.ae', 'AE', 'uae', lambda: dg(12)),
    _bank('Bank of Sharjah', ['bank of sharjah'], 'Bank of Sharjah', 'bankofsharjah.com', 'AE', 'uae', lambda: dg(12)),
    _bank('Commercial Bank International', ['commercial bank international', 'cbi'], 'CBI', 'cbiuae.com', 'AE', 'uae', lambda: dg(12)),
    _bank('National Bank of Umm Al Qaiwain', ['national bank of umm al qaiwain', 'nbq'], 'NBQ', 'nbq.ae', 'AE', 'uae', lambda: dg(12)),
    # UAE Islamic
    _bank('Emirates Islamic', ['emirates islamic'], 'Emirates Islamic', 'emiratesislamic.ae', 'AE', 'uae', lambda: dg(13), True),
    _bank('Dubai Islamic Bank', ['dubai islamic bank', 'dib'], 'DIB', 'dib.ae', 'AE', 'uae', lambda: dg(12), True),
    _bank('Abu Dhabi Islamic Bank', ['abu dhabi islamic bank', 'adib'], 'ADIB', 'adib.ae', 'AE', 'uae', lambda: dg(11), True),
    _bank('Ajman Bank', ['ajman bank'], 'Ajman Bank', 'ajmanbank.ae', 'AE', 'uae', lambda: dg(12), True),
    _bank('Sharjah Islamic Bank', ['sharjah islamic bank'], 'SIB', 'sib.ae', 'AE', 'uae', lambda: dg(12), True),
    _bank('Al Hilal Bank', ['al hilal'], 'Al Hilal Bank', 'alhilalbank.ae', 'AE', 'uae', lambda: dg(12), True),
    # global
    _bank('HSBC', ['hsbc'], 'HSBC', 'hsbc.ae', None, 'global', lambda: dg(12)),
    _bank('Citibank', ['citibank', 'citi'], 'Citi', 'citi.com', None, 'global', lambda: dg(10)),
    _bank('Standard Chartered', ['standard chartered'], 'Standard Chartered', 'sc.com', None, 'global', lambda: dg(11)),
]


def pick_bank(typ=None, country=None, islamic=None):
    pool = BANKS
    if typ:
        typs = typ if isinstance(typ, (list, tuple)) else [typ]
        pool = [b for b in pool if b['typ'] in typs]
    if country:
        pool = [b for b in pool if b['country'] == country]
    if islamic is not None:
        pool = [b for b in pool if b['islamic'] == islamic]
    return R.choice(pool)


def de(kind, bank, country=None, **kw):
    e = {'kind': kind}
    if kw.get('kind_alt'):
        e['kind_alt'] = kw.pop('kind_alt')
    kw.pop('kind_alt', None)
    e['bank'] = bank['name']
    e['bank_aliases'] = bank['aliases']
    e['country'] = country
    e.update(kw)
    return clean(e)


def mat_amt(principal, rate_bps, d0, d1, quarterly=True):
    yrs = (d1 - d0).days / 365.0
    r = rate_bps / 10000.0
    if quarterly:
        v = principal * (1 + r / 4) ** (4 * yrs)
    else:
        v = principal * (1 + r * yrs)
    return int(round(v / 100.0)) * 100


def add_months(d, m):
    y, mo = divmod(d.month - 1 + m, 12)
    y += d.year
    mo += 1
    day = min(d.day, [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mo - 1])
    return dt.date(y, mo, day)


def rate_txt(bps, st=None):
    st = st or R.choice(['pct', 'pa', 'pct_pa', 'roi'])
    v = f'{bps / 100:.2f}'
    return {'pct': f'{v}%', 'pa': f'{v} % p.a.', 'pct_pa': f'{v}% per annum',
            'roi': f'{v}%'}[st]


def fmt_money(minor, cur):
    return inr(minor, ms_in()) if cur == 'INR' else aed(minor, ms_ae())


def bank_cur(b):
    return 'AED' if b['country'] == 'AE' else 'INR'


# ----------------------------------------------------------- opened

def f_psu_etdr():
    b = pick_bank('psu')
    d, at = recv('IN')
    start = d - days(R.randint(0, 2))
    m = R.choice([12, 18, 24, 36, 60])
    end = add_months(start, m)
    p = R.choice([50000, 100000, 150000, 200000, 250000, 300000, 500000]) * 100
    rate = R.choice([625, 650, 675, 680, 700, 710, 725, 730, 745])
    ma = mat_amt(p, rate, start, end)
    acct = b['acct']()
    ms = R.choice(['rs', 'inr', 'rsg'])
    body = f"""Dear Customer,

Your e-Term Deposit has been opened successfully through Internet Banking.

Deposit Account No. : {mask(acct, 4)}
Amount             : {inr(p, ms)}
Rate of Interest   : {rate_txt(rate)}
Date of Deposit    : {fdate(start, 'dmy')}
Maturity Date      : {fdate(end, 'dmy')}
Maturity Value     : {inr(ma, ms)}
Interest Payout    : On maturity (cumulative)

The deposit receipt can be downloaded from the e-Services menu.

{b['name']}
This is a system generated mail. Please do not reply."""
    return case('opened', 'IN', ['psu', 'table', 'masked'],
                f"{b['short']} <alerts@{b['domain']}>",
                'e-Term Deposit opened', body, at,
                de('opened', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(),
                   maturity_amount_minor=ma, last4=acct[-4:]))


def f_sfb_senior():
    b = pick_bank('sfb')
    d, at = recv('IN')
    start = d - days(R.randint(0, 2))
    dd = R.choice([444, 500, 555, 600, 750, 888])
    end = start + days(dd)
    p = R.choice([100000, 200000, 300000, 450000, 500000]) * 100
    base = R.choice([775, 800, 825, 850])
    rate = base + 50
    ma = mat_amt(p, rate, start, end)
    acct = b['acct']()
    body = f"""Dear {person()},

Thank you for booking a Fixed Deposit with {b['short']}. Here are the details:

FD Number: {acct}
Deposit amount: {inr(p, 'sym')}
Tenure: {dd} days
Interest rate: {rate_txt(rate, 'pa')} (includes 0.50% additional rate for senior citizens)
Start date: {fdate(start, ds())}
Maturity date: {fdate(end, ds())}
Maturity amount: {inr(ma, 'sym')}

Deposits are insured up to Rs 5 lakh per depositor by DICGC.

Warm regards,
{b['name']}"""
    return case('opened', 'IN', ['small_finance_bank', 'senior_citizen'],
                f"{b['short']} <care@{b['domain']}>",
                'Your Fixed Deposit is booked', body, at,
                de('opened', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(),
                   maturity_amount_minor=ma, last4=acct[-4:]))


def f_coop_caps():
    b = pick_bank('coop')
    d, at = recv('IN')
    start = d
    dd = R.choice([366, 400, 455, 500, 730])
    end = start + days(dd)
    p = R.choice([25000, 50000, 100000, 200000]) * 100
    rate = R.choice([700, 725, 740, 750, 775])
    ma = mat_amt(p, rate, start, end)
    acct = b['acct']()
    body = (f"FD A/C NO {acct} OPENED FOR {inr(p, 'caps')} @{rate / 100:.2f}% FOR {dd} DAYS. "
            f"MAT DT {fdate(end, 'dmy')} MAT AMT {inr(ma, 'caps')}. {b['short'].upper()}")
    return case('opened', 'IN', ['cooperative', 'all_caps', 'sms_style'],
                f"{b['short']} <sms@{b['domain']}>", 'FD OPENED', body, at,
                de('opened', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   matures_on=end.isoformat(), maturity_amount_minor=ma, last4=acct[-4:]))


def f_uae_islamic_attachment():
    b = pick_bank('uae', islamic=True)
    d, at = recv('AE')
    start = d - days(R.randint(0, 2))
    m = R.choice([3, 6, 12])
    end = add_months(start, m)
    p = R.choice([25000, 50000, 75000, 100000, 250000]) * 100
    rate = R.choice([340, 365, 380, 400, 410, 425])
    acct = b['acct']()
    product = R.choice(['Wakala Term Deposit', 'Mudaraba Term Investment Deposit', 'Islamic Term Deposit'])
    body = f"""Dear Customer,

We confirm the booking of your {product} as follows:

Investment amount: {aed(p, ms_ae())}
Tenor: {m} months
Expected profit rate: {rate_txt(rate, 'pa')}
Value date: {fdate(start, ds())}
Maturity date: {fdate(end, ds())}

Profit is not guaranteed and will be distributed as per the actual profit earned, in line with the Fatwa and Sharia Supervisory Board approvals.

Please find attached your deposit confirmation.

{b['name']}

Attachment: Deposit_Confirmation_{acct}.pdf"""
    return case('opened', 'AE', ['islamic', 'expected_profit', 'attachment_name'],
                f"{b['short']} <deposits@{b['domain']}>",
                f'{product} confirmation', body, at,
                de('opened', b, 'AE', currency='AED', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(), last4=acct[-4:]))


def f_uae_conv_alt():
    b = pick_bank('uae', islamic=False)
    d, at = recv('AE')
    start = d - days(R.randint(0, 1))
    m = R.choice([1, 3, 6, 12])
    end = add_months(start, m)
    p = R.choice([10000, 20000, 50000, 80000, 150000]) * 100
    rate = R.choice([300, 325, 350, 375, 390, 410])
    ma = mat_amt(p, rate, start, end, quarterly=False)
    acct = b['acct']()
    body = f"""[image: {b['short']}]

Your fixed deposit is open

[image: Deposit amount {aed(p, 'aed')}]

Deposit no.  {mask(acct, 4, '*')}
Rate         {rate_txt(rate, 'pct')} p.a.
Start        {fdate(start, 'dmony_sp')}
Maturity     {fdate(end, 'dmony_sp')}
At maturity  {aed(ma, 'aed')}

[image: Download the app]
{b['name']} | Licensed by the Central Bank of the UAE"""
    return case('opened', 'AE', ['alt_text', 'html_to_text'],
                f"{b['short']} <noreply@{b['domain']}>",
                'Your fixed deposit is open', body, at,
                de('opened', b, 'AE', currency='AED', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(),
                   maturity_amount_minor=ma, last4=acct[-4:]))


def f_subject_only():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'pvt'] if c == 'IN' else 'uae')
    d, at = recv(c)
    start = d
    m = R.choice([12, 24, 6])
    end = add_months(start, m)
    p = (R.choice([100000, 500000, 200000]) if c == 'IN' else R.choice([20000, 50000, 100000])) * 100
    rate = R.choice([700, 710, 725]) if c == 'IN' else R.choice([350, 375, 400])
    acct = b['acct']()
    amt = inr(p, 'inr') if c == 'IN' else aed(p, 'aed')
    subj = f'FD {acct[-4:]} booked: {amt} @ {rate / 100:.2f}% till {fdate(end, "dmony")}'
    body = f"""Your fixed deposit has been booked. Details are in the subject line.

Regards,
Branch Operations
{b['name']}"""
    return case('opened', c, ['subject_only'],
                f"{b['short']} Branch <branch@{b['domain']}>", subj, body, at,
                de('opened', b, c, currency=bank_cur(b), principal_minor=p, rate_bps=rate,
                   matures_on=end.isoformat(), last4=acct[-4:]))


def f_corporate_fd():
    b = pick_bank('nbfc')
    d, at = recv('IN')
    start = d - days(R.randint(1, 4))
    m = R.choice([12, 24, 36, 44, 60])
    end = add_months(start, m)
    p = R.choice([50000, 100000, 200000, 500000]) * 100
    rate = R.choice([760, 785, 805, 830, 850])
    ma = mat_amt(p, rate, start, end, quarterly=False)
    acct = b['acct']()
    body = f"""FIXED DEPOSIT RECEIPT (E-RECEIPT)

Depositor: {person()}
FDR No.: {acct}
Scheme: Cumulative
Amount of deposit: {inr(p, ms_in())}
Rate of interest: {rate_txt(rate)} p.a. (compounded annually)
Date of deposit: {fdate(start, 'dmy')}
Period: {m} months
Date of maturity: {fdate(end, 'dmy')}
Maturity amount: {inr(ma, ms_in())}

Company fixed deposits are not insured by DICGC. The company is registered with the Reserve Bank of India as a deposit taking NBFC; the RBI does not accept responsibility for the repayment of deposits.

{b['name']}"""
    return case('opened', 'IN', ['corporate_fd'],
                f"{b['short']} Deposits <fd@{b['domain']}>",
                'Your Fixed Deposit e-receipt', body, at,
                de('opened', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(),
                   maturity_amount_minor=ma, last4=acct[-4:]))


def f_nre_two_cur():
    b = pick_bank(['psu', 'pvt'])
    d, at = recv('AE')
    start = d - days(R.randint(0, 2))
    m = R.choice([12, 24, 36])
    end = add_months(start, m)
    p = R.choice([500000, 1000000, 1500000, 2500000]) * 100
    rate = R.choice([660, 700, 725, 735])
    acct = b['acct']()
    aedv = round(p / 22.8)
    body = f"""Dear NRI Customer,

Your NRE Term Deposit has been opened from your remittance.

Remittance received: AED {aedv // 100:,}.{aedv % 100:02d}
Deposit amount: {inr(p, 'inr')}
Deposit account: {mask(acct, 4)}
Rate: {rate_txt(rate)}
Value date: {fdate(start, ds())}
Due date: {fdate(end, ds())}

Interest on NRE deposits is tax free in India and fully repatriable.

NRI Services, {b['name']}"""
    return case('opened', 'IN', ['nre', 'two_currencies'],
                f"{b['short']} NRI <nri@{b['domain']}>",
                'NRE Term Deposit opened', body, at,
                de('opened', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(), last4=acct[-4:]))


def f_global_bank():
    b = pick_bank('global')
    d, at = recv('AE')
    say_uae = R.random() < 0.5
    start = d - days(R.randint(0, 2))
    m = R.choice([1, 3, 6])
    end = add_months(start, m)
    p = R.choice([15000, 30000, 60000, 120000]) * 100
    rate = R.choice([310, 335, 360, 385])
    acct = b['acct']()
    uae_name = {'HSBC': 'HSBC Bank Middle East Limited, UAE branch',
                'Citibank': 'Citibank N.A., UAE',
                'Standard Chartered': 'Standard Chartered Bank, UAE'}[b['name']]
    where = uae_name if say_uae else b['name']
    body = f"""Time Deposit Confirmation

Reference: TD{acct}
Principal: AED {p // 100:,}.00
Interest rate: {rate / 100:.2f}% p.a.
Start date: {fdate(start, 'day_long')}
Maturity date: {fdate(end, 'day_long')}
Instruction at maturity: Credit principal and interest to current account

{where}"""
    return case('opened', 'AE', ['global_bank'] + (['says_uae'] if say_uae else []),
                f"{b['short']} <alerts@{b['domain']}>",
                'Time Deposit Confirmation', body, at,
                de('opened', b, 'AE' if say_uae else None, currency='AED', principal_minor=p,
                   rate_bps=rate, start_on=start.isoformat(), matures_on=end.isoformat(),
                   last4=acct[-4:]))


def f_tax_saver():
    b = pick_bank('psu')
    d, at = recv('IN')
    start = d - days(R.randint(0, 2))
    end = add_months(start, 60)
    p = R.choice([50000, 100000, 150000]) * 100
    rate = R.choice([625, 650, 675])
    ma = mat_amt(p, rate, start, end)
    acct = b['acct']()
    body = f"""Tax Saver Fixed Deposit opened

Dear Customer, your Tax Saving Term Deposit under Section 80C is open.

Account: {acct}
Amount: {inr(p, ms_in())}
Lock-in: 5 years (premature withdrawal not allowed)
ROI: {rate_txt(rate)}
Opened on: {fdate(start, 'dmyd')}
Matures on: {fdate(end, 'dmyd')}
Maturity value: {inr(ma, ms_in())}

{b['name']}"""
    return case('opened', 'IN', ['tax_saver', 'lock_in'],
                f"{b['short']} <alerts@{b['domain']}>",
                'Tax Saver FD opened', body, at,
                de('opened', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(),
                   maturity_amount_minor=ma, last4=acct[-4:]))


def f_legal_long():
    b = pick_bank(['psu', 'pvt'])
    d, at = recv('IN')
    start = d - days(R.randint(0, 3))
    m = R.choice([13, 15, 25])
    end = add_months(start, m)
    p = R.choice([300000, 400000, 750000]) * 100
    rate = R.choice([690, 715, 740])
    acct = b['acct']()
    body = f"""TERM DEPOSIT ADVICE

Branch: {R.choice(['Ernakulam North', 'Thrissur Main', 'Mangaluru Hampankatta', 'Coimbatore RS Puram', 'Nashik Road'])}

Dear Sir/Madam,

We are pleased to advise that a term deposit has been opened in your name(s) on the terms below. Please read the general conditions carefully.

1. The deposit of {inr(p, 'rs')} (Rupees {words_in(p // 100)} only) has been accepted on {fdate(start, 'dmy')} for a period of {m} months.

2. Interest at the rate of {rate_txt(rate, 'pct_pa')} will be compounded quarterly and paid along with the principal on maturity, that is on {fdate(end, 'dmy')}.

3. Premature withdrawal is permitted at the discretion of the bank, subject to a penalty of 1% on the rate applicable for the period the deposit has remained with the bank.

4. Tax will be deducted at source as per the Income Tax Act, 1961, unless Form 15G/15H is submitted at the beginning of each financial year.

5. In the event of the death of a depositor, the amount will be paid to the nominee, survivor(s) or legal heirs, as the case may be.

6. Deposit account number {acct} should be quoted in all correspondence.

7. The bank reserves the right to revise these conditions with notice as required by the Reserve Bank of India.

Yours faithfully,
Branch Manager
{b['name']}"""
    return case('opened', 'IN', ['legal_letter', 'long', 'amount_in_words'],
                f"{b['short']} <branch@{b['domain']}>",
                'Term Deposit Advice', body, at,
                de('opened', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(), last4=acct[-4:]))


# ----------------------------------------------------------- renewed

def f_psu_renewed_oldnew():
    b = pick_bank(['psu', 'coop'])
    d, at = recv('IN')
    start = d - days(R.randint(0, 2))
    m = R.choice([12, 24])
    end = add_months(start, m)
    p = R.randint(100000, 600000) * 100 + R.randint(0, 99)
    rate = R.choice([650, 675, 700, 725])
    ma = mat_amt(p, rate, start, end)
    old, new = b['acct'](), b['acct']()
    body = f"""Renewal Advice

Your term deposit no. {old} matured on {fdate(start, 'dmy')} and has been renewed as per your standing instructions.

New Deposit No.: {new}
Renewed Amount: {inr(p, 'rs')}
Period: {m} months
Rate: {rate_txt(rate)}
Renewal Date: {fdate(start, 'dmy')}
New Maturity Date: {fdate(end, 'dmy')}
Maturity Value: {inr(ma, 'rs')}

{b['name']}"""
    return case('renewed', 'IN', ['old_new_numbers'],
                f"{b['short']} <alerts@{b['domain']}>", 'Renewal Advice', body, at,
                de('renewed', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(),
                   maturity_amount_minor=ma, last4=new[-4:]))


def f_uae_auto_renewed():
    b = pick_bank('uae')
    d, at = recv('AE')
    start = d - days(R.randint(0, 2))
    m = R.choice([1, 3, 6, 12])
    end = add_months(start, m)
    p = R.randint(10000, 200000) * 100 + R.choice([0, 0, 37, 1250])
    rate = R.choice([300, 325, 350, 385, 400])
    acct = b['acct']()
    word = 'expected profit rate' if b['islamic'] else 'interest rate'
    body = f"""Dear Customer,

Your deposit {mask(acct, 4)} was automatically renewed on {fdate(start, ds())} for {m} month{'s' if m > 1 else ''}.

Renewed amount: {aed(p, ms_ae())}
New {word}: {rate / 100:.2f}% p.a.
New maturity date: {fdate(end, ds())}

To change your maturity instructions, use mobile banking or visit a branch.

{b['name']}"""
    return case('renewed', 'AE', ['auto_renewed'] + (['islamic'] if b['islamic'] else []),
                f"{b['short']} <alerts@{b['domain']}>", 'Deposit renewed', body, at,
                de('renewed', b, 'AE', currency='AED', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(), last4=acct[-4:]))


def f_sfb_renewed_caps():
    b = pick_bank(['sfb', 'coop'])
    d, at = recv('IN')
    start = d - days(1)
    dd = R.choice([365, 400, 444, 555])
    end = start + days(dd)
    p = R.randint(50000, 400000) * 100
    rate = R.choice([800, 825, 850, 875, 900])
    acct = b['acct']()
    body = (f"YOUR FD {acct} RENEWED ON {fdate(start, 'dmon_up')} FOR {inr(p, 'caps')} "
            f"AT {rate / 100:.2f}% P.A. FOR {dd} DAYS. NEW MATURITY {fdate(end, 'dmon_up')}. - {b['short'].upper()}")
    return case('renewed', 'IN', ['all_caps', 'sms_style'],
                f"{b['short']} <sms@{b['domain']}>", 'FD RENEWED', body, at,
                de('renewed', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(), last4=acct[-4:]))


def f_renewed_pipes():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['pvt', 'psu'] if c == 'IN' else 'uae')
    d, at = recv(c)
    start = d - days(R.randint(0, 2))
    m = R.choice([6, 12])
    end = add_months(start, m)
    p = (R.randint(100000, 900000) if c == 'IN' else R.randint(20000, 150000)) * 100
    rate = R.choice([650, 700, 725]) if c == 'IN' else R.choice([325, 360, 390])
    acct = b['acct']()
    body = f"""Deposit renewal summary

| Deposit no. | Principal | Rate | From | To |
|---|---|---|---|---|
| {acct} | {fmt_money(p, bank_cur(b))} | {rate / 100:.2f}% | {fdate(start, 'dmy')} | {fdate(end, 'dmy')} |

The deposit above has been renewed on maturity.

{b['name']}"""
    return case('renewed', c, ['pipe_table'],
                f"{b['short']} <deposits@{b['domain']}>", 'Deposit renewal summary', body, at,
                de('renewed', b, c, currency=bank_cur(b), principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(), last4=acct[-4:]))


# ----------------------------------------------------------- matured

def f_psu_matured_tds():
    b = pick_bank(['psu', 'pvt'])
    d, at = recv('IN')
    end = d - days(R.randint(0, 2))
    p = R.choice([100000, 200000, 300000, 500000]) * 100
    rate = R.choice([650, 680, 700, 725])
    start = add_months(end, -12)
    ma = mat_amt(p, rate, start, end)
    tds = (ma - p) // 10
    acct = b['acct']()
    ms = ms_in()
    body = f"""Dear Customer,

Your Fixed Deposit {mask(acct, 4)} has matured on {fdate(end, ds())}.

Principal: {inr(p, ms)}
Gross maturity amount: {inr(ma, ms)}
TDS deducted: {inr(tds, ms)}
Net amount credited to your savings account: {inr(ma - tds, ms)}

{b['name']}"""
    return case('matured', 'IN', ['tds', 'gross_and_net'],
                f"{b['short']} <alerts@{b['domain']}>", 'Fixed Deposit matured', body, at,
                de('matured', b, 'IN', currency='INR', principal_minor=p,
                   matures_on=end.isoformat(), maturity_amount_minor=ma, last4=acct[-4:]))


def f_uae_islamic_matured():
    b = pick_bank('uae', islamic=True)
    d, at = recv('AE')
    end = d - days(R.randint(0, 2))
    p = R.choice([25000, 50000, 100000]) * 100
    profit = R.randint(300, 4000) * 100 + R.randint(0, 99)
    acct = b['acct']()
    body = f"""Dear Customer,

Your Term Investment Deposit {acct} matured on {fdate(end, ds())}.

Investment amount: {aed(p, ms_ae())}
Profit paid: {aed(profit, ms_ae())}
Total credited: {aed(p + profit, ms_ae())}

The total amount has been credited to your current account.

{b['name']}"""
    return case('matured', 'AE', ['islamic', 'profit'],
                f"{b['short']} <deposits@{b['domain']}>", 'Deposit matured', body, at,
                de('matured', b, 'AE', currency='AED', principal_minor=p,
                   matures_on=end.isoformat(), maturity_amount_minor=p + profit,
                   last4=acct[-4:]))


def f_coop_matured_sms():
    b = pick_bank(['coop', 'sfb'])
    d, at = recv('IN')
    end = d - days(R.randint(0, 1))
    p = R.choice([25000, 50000, 100000]) * 100
    ma = p + R.randint(1500, 9000) * 100
    acct = b['acct']()
    body = (f"Dear Customer, FD a/c XX{acct[-4:]} matured on {fdate(end, 'dmonyy')}. "
            f"Maturity proceeds {inr(ma, 'rsdot')} credited to SB a/c. -{b['short']}")
    return case('matured', 'IN', ['sms_style', 'masked'],
                f"{b['short']} <sms@{b['domain']}>", 'FD matured', body, at,
                de('matured', b, 'IN', currency='INR', matures_on=end.isoformat(),
                   maturity_amount_minor=ma, last4=acct[-4:]))


def f_corp_matured():
    b = pick_bank('nbfc')
    d, at = recv('IN')
    end = d - days(R.randint(0, 3))
    p = R.choice([100000, 200000, 500000]) * 100
    rate = R.choice([780, 810, 840])
    start = add_months(end, -36)
    ma = mat_amt(p, rate, start, end, quarterly=False)
    acct = b['acct']()
    body = f"""Maturity intimation

FDR No.: {acct}
Deposit amount: {inr(p, 'rs')}
Rate: {rate_txt(rate)}
Deposit date: {fdate(start, 'dmy')}
Maturity date: {fdate(end, 'dmy')}
Maturity amount: {inr(ma, 'rs')}

The maturity amount has been paid by NEFT to your registered bank account.

{b['name']}"""
    return case('matured', 'IN', ['corporate_fd'],
                f"{b['short']} <fd@{b['domain']}>", 'Maturity intimation', body, at,
                de('matured', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   start_on=start.isoformat(), matures_on=end.isoformat(),
                   maturity_amount_minor=ma, last4=acct[-4:]))


# ----------------------------------------------------------- closed

def f_premature_two_rates():
    b = pick_bank(['psu', 'pvt', 'sfb'])
    d, at = recv('IN')
    p = R.choice([100000, 250000, 300000]) * 100
    rate = R.choice([700, 725, 750])
    paid = p + R.randint(2000, 15000) * 100
    acct = b['acct']()
    body = f"""Dear Customer,

As requested, your Fixed Deposit {acct} has been closed prematurely on {fdate(d - days(1), ds())}.

Principal: {inr(p, 'rs')}
Contracted rate: {rate / 100:.2f}%
Rate applied (after 1% penalty): {(rate - 100) / 100:.2f}%
Amount paid to your account: {inr(paid, 'rs')}

{b['name']}"""
    return case('closed', 'IN', ['premature', 'two_rates'],
                f"{b['short']} <alerts@{b['domain']}>", 'FD closed', body, at,
                de('closed', b, 'IN', currency='INR', principal_minor=p, last4=acct[-4:]))


def f_premature_single_rate():
    b = pick_bank(['psu', 'coop', 'pvt'])
    d, at = recv('IN')
    p = R.choice([50000, 150000, 200000]) * 100
    rate = R.choice([675, 700, 715])
    acct = b['acct']()
    body = f"""Your term deposit account {acct} (amount {inr(p, ms_in())}, rate {rate / 100:.2f}% p.a.) has been closed before maturity at your request. Proceeds have been credited to your savings account. Penalty for premature closure has been applied as per bank rules.

{b['name']}"""
    return case('closed', 'IN', ['premature', 'single_rate'],
                f"{b['short']} <alerts@{b['domain']}>", 'Deposit closed before maturity', body, at,
                de('closed', b, 'IN', currency='INR', principal_minor=p, rate_bps=rate,
                   last4=acct[-4:]))


def f_uae_broken():
    b = pick_bank('uae')
    d, at = recv('AE')
    p = R.choice([20000, 50000, 75000]) * 100
    acct = b['acct']()
    body = f"""Dear Customer,

Your early withdrawal request has been processed. Fixed deposit {mask(acct, 4)} of {aed(p, ms_ae())} has been liquidated on {fdate(d, ds())}. As the deposit was withdrawn before maturity, {'no profit' if b['islamic'] else 'no interest'} is payable for the broken period.

The principal has been credited to your account.

{b['name']}"""
    return case('closed', 'AE', ['early_withdrawal'],
                f"{b['short']} <alerts@{b['domain']}>", 'Early withdrawal processed', body, at,
                de('closed', b, 'AE', currency='AED', principal_minor=p, last4=acct[-4:]))


def f_caps_closed():
    b = pick_bank(['coop', 'psu'])
    d, at = recv('IN')
    p = R.choice([30000, 60000, 120000]) * 100
    acct = b['acct']()
    body = f"TD A/C {acct} FOR {inr(p, 'caps')} CLOSED ON {fdate(d, 'dmyd')} (PREMATURE). PROCEEDS CREDITED TO SB A/C. {b['name'].upper()}"
    return case('closed', 'IN', ['all_caps', 'sms_style', 'premature'],
                f"{b['short']} <sms@{b['domain']}>", 'TD CLOSED', body, at,
                de('closed', b, 'IN', currency='INR', principal_minor=p, last4=acct[-4:]))


# ----------------------------------------------------------- renewal notices

def f_notice_in():
    b = pick_bank(['psu', 'pvt', 'sfb', 'coop'])
    d, at = recv('IN')
    end = d + days(R.randint(5, 25))
    p = R.choice([100000, 200000, 350000, 500000]) * 100
    acct = b['acct']()
    show_rate = R.random() < 0.5
    rate = R.choice([675, 700, 725])
    rline = f'\nCurrent rate: {rate_txt(rate)}' if show_rate else ''
    body = f"""Dear Customer,

Your Fixed Deposit is maturing soon.

Deposit No.: {mask(acct, 4)}
Principal: {inr(p, ms_in())}{rline}
Maturity Date: {fdate(end, ds())}

As per your instructions, the deposit will be auto renewed for the same period at the rate prevailing on the date of maturity. To change this, visit the branch or use net banking before the maturity date.

{b['name']}"""
    return case('renewal_notice', 'IN', ['auto_renewal_notice'],
                f"{b['short']} <alerts@{b['domain']}>", 'FD maturing soon', body, at,
                de('renewed', b, 'IN', kind_alt='matured', currency='INR', principal_minor=p,
                   rate_bps=rate if show_rate else None, matures_on=end.isoformat(),
                   last4=acct[-4:]))


def f_notice_uae():
    b = pick_bank('uae')
    d, at = recv('AE')
    end = d + days(R.randint(5, 25))
    p = R.choice([20000, 50000, 100000, 300000]) * 100
    rate = R.choice([320, 350, 380, 410])
    acct = b['acct']()
    m = R.choice([3, 6, 12])
    word = 'expected profit rate' if b['islamic'] else 'rate'
    body = f"""Your deposit matures on {fdate(end, ds())}.

Deposit {mask(acct, 4)} | {aed(p, ms_ae())} | current {word} {rate / 100:.2f}% p.a.

If we don't hear from you, it will be rolled over for another {m} months at the rate on the day of rollover.

{b['name']}"""
    return case('renewal_notice', 'AE', ['rollover_notice'],
                f"{b['short']} <alerts@{b['domain']}>", 'Your deposit is maturing', body, at,
                de('renewed', b, 'AE', kind_alt='matured', currency='AED', principal_minor=p,
                   rate_bps=rate, matures_on=end.isoformat(), last4=acct[-4:]))


def f_notice_caps():
    b = pick_bank(['coop', 'psu', 'sfb'])
    d, at = recv('IN')
    end = d + days(R.randint(3, 15))
    p = R.choice([40000, 75000, 150000]) * 100
    acct = b['acct']()
    body = f"YOUR FD XX{acct[-4:]} OF {inr(p, 'caps')} MATURES ON {fdate(end, 'dmy')} AND WILL BE AUTO RENEWED. CONTACT BRANCH TO CHANGE. {b['short'].upper()}"
    return case('renewal_notice', 'IN', ['all_caps', 'sms_style'],
                f"{b['short']} <sms@{b['domain']}>", 'FD MATURITY', body, at,
                de('renewed', b, 'IN', kind_alt='matured', currency='INR', principal_minor=p,
                   matures_on=end.isoformat(), last4=acct[-4:]))


def f_notice_legal():
    b = pick_bank(['psu', 'pvt'])
    d, at = recv('IN')
    end = d + days(R.randint(10, 30))
    p = R.choice([300000, 600000, 1000000]) * 100
    acct = b['acct']()
    body = f"""INTIMATION OF MATURITY OF TERM DEPOSIT

Dear Sir/Madam,

This is to inform you that your Term Deposit Account No. {acct} for {inr(p, 'rs')} is due for maturity on {fdate(end, 'dmy')}.

In accordance with the Reserve Bank of India directions on interest rate on deposits, where no instruction is received from the depositor, the deposit shall be renewed automatically for a period equal to the original period at the rate of interest applicable on the date of maturity. Overdue deposits that are not renewed shall earn interest at the savings bank rate or the contracted rate, whichever is lower, for the overdue period.

Depositors are advised to submit Form 15G/15H, if eligible, to avoid deduction of tax at source on the renewed deposit.

Yours faithfully,
Manager
{b['name']}"""
    return case('renewal_notice', 'IN', ['legal_letter', 'long'],
                f"{b['short']} <branch@{b['domain']}>", 'Intimation of maturity', body, at,
                de('renewed', b, 'IN', kind_alt='matured', currency='INR', principal_minor=p,
                   matures_on=end.isoformat(), last4=acct[-4:]))


def f_notice_subject():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'sfb'] if c == 'IN' else 'uae')
    d, at = recv(c)
    end = d + days(R.randint(5, 20))
    p = (R.choice([100000, 250000]) if c == 'IN' else R.choice([25000, 60000])) * 100
    acct = b['acct']()
    subj = f"Deposit {acct[-4:]} of {fmt_money(p, bank_cur(b))} matures {fdate(end, 'dmony_sp')} - auto renewal"
    body = f"""Hello,

This is a reminder about your deposit. If you want to change the renewal instruction, please do so before maturity.

{b['name']}"""
    return case('renewal_notice', c, ['subject_only'],
                f"{b['short']} <alerts@{b['domain']}>", subj, body, at,
                de('renewed', b, c, kind_alt='matured', currency=bank_cur(b), principal_minor=p,
                   matures_on=end.isoformat(), last4=acct[-4:]))


DEP_POS = [
    (f_psu_etdr, 4), (f_sfb_senior, 3), (f_coop_caps, 3), (f_uae_islamic_attachment, 3),
    (f_uae_conv_alt, 3), (f_subject_only, 3), (f_corporate_fd, 3), (f_nre_two_cur, 2),
    (f_global_bank, 3), (f_tax_saver, 2), (f_legal_long, 2),
    (f_psu_renewed_oldnew, 3), (f_uae_auto_renewed, 4), (f_sfb_renewed_caps, 2),
    (f_renewed_pipes, 2),
    (f_psu_matured_tds, 3), (f_uae_islamic_matured, 3), (f_coop_matured_sms, 3),
    (f_corp_matured, 2),
    (f_premature_two_rates, 3), (f_premature_single_rate, 3), (f_uae_broken, 3),
    (f_caps_closed, 2),
    (f_notice_in, 4), (f_notice_uae, 4), (f_notice_caps, 3), (f_notice_legal, 2),
    (f_notice_subject, 2),
]


# ======================================================= deposit negatives

def g_rate_card():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'sfb', 'coop', 'pvt'] if c == 'IN' else 'uae')
    d, at = recv(c)
    if c == 'IN':
        rows = '\n'.join(f'{t:<22} {r / 100:.2f}%   {(r + 50) / 100:.2f}%' for t, r in
                         [('7 to 45 days', 350), ('1 year', R.choice([680, 700])),
                          ('444 days (special)', R.choice([725, 745, 760])), ('2 to 3 years', 700),
                          ('5 to 10 years', 650)])
        body = f"""Revised Fixed Deposit rates w.e.f. {fdate(d + days(1), 'dmy')}

Tenure                 General  Senior citizens
{rows}

Rates are for deposits below Rs 3 crore and subject to change without notice.

{b['name']}"""
    else:
        body = f"""New fixed deposit rates are here

1 month  {R.choice([2.75, 3.00])}% p.a.
3 months {R.choice([3.25, 3.50])}% p.a.
6 months {R.choice([3.60, 3.75])}% p.a.
12 months {R.choice([3.90, 4.00])}% p.a.

Minimum deposit AED 10,000. Book in the app in seconds.

{b['name']}"""
    return neg('fneg_rate_card', c, ['rate_card'], f"{b['short']} <offers@{b['domain']}>",
               'Fixed deposit rates updated', body, at)


def g_calculator():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'sfb', 'nbfc'] if c == 'IN' else 'uae')
    d, at = recv(c)
    p = (R.choice([100000, 500000]) if c == 'IN' else R.choice([50000, 100000])) * 100
    rate = R.choice([710, 750, 800]) if c == 'IN' else R.choice([350, 400])
    end = add_months(d, 24)
    ma = mat_amt(p, rate, d, end)
    body = f"""Your FD calculation

Deposit amount: {fmt_money(p, bank_cur(b))}
Tenure: 24 months
Interest rate: {rate / 100:.2f}% p.a.
Maturity date (if booked today): {fdate(end, 'dmy')}
Maturity value: {fmt_money(ma, bank_cur(b))}

This is an illustration only. Book your FD now to lock in this rate.

{b['name']}"""
    return neg('fneg_calculator', c, ['calculator'], f"{b['short']} <calculator@{b['domain']}>",
               'Your FD calculation', body, at)


def g_loan_against_fd():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'pvt'] if c == 'IN' else 'uae')
    d, at = recv(c)
    body = f"""Need funds? Don't break your fixed deposit.

Get an instant loan or overdraft of up to 90% of your FD value at just 1% above your deposit rate. Your deposit {mask(b['acct'](), 4)} keeps earning interest.

Apply in two clicks.

{b['name']}"""
    return neg('fneg_loan_against_fd', c, ['loan_offer'], f"{b['short']} <offers@{b['domain']}>",
               'Instant loan against your FD', body, at)


def g_rd():
    b = pick_bank(['psu', 'coop', 'sfb'])
    d, at = recv('IN')
    inst = R.choice([2000, 5000, 10000]) * 100
    acct = b['acct']()
    body = f"""Recurring Deposit instalment received

RD Account: {mask(acct, 4)}
Instalment: {inr(inst, 'rs')}
Instalment no: {R.randint(3, 40)} of 60
Date: {fdate(d, 'dmy')}
Maturity date: {fdate(add_months(d, R.randint(20, 57)), 'dmy')}

{b['name']}"""
    return neg('fneg_rd', 'IN', ['recurring_deposit'], f"{b['short']} <alerts@{b['domain']}>",
               'RD instalment received', body, at)


def g_sb_interest():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'pvt'] if c == 'IN' else 'uae')
    d, at = recv(c)
    amt = R.randint(100, 9000) * 100 + R.randint(0, 99)
    body = f"Interest of {fmt_money(amt, bank_cur(b))} has been credited to your savings account XX{dg(4)} on {fdate(d, 'dmy')}. Available balance updated. -{b['short']}"
    return neg('fneg_sb_interest', c, ['savings_interest', 'sms_style'],
               f"{b['short']} <alerts@{b['domain']}>", 'Interest credited', body, at)


def g_interest_cert():
    b = pick_bank(['psu', 'pvt', 'sfb'])
    d, at = recv('IN')
    body = f"""Interest Certificate for FY 2026-27 (provisional)

Customer ID: {dg(9)}
Deposit account          Interest paid/accrued   TDS
{mask(b['acct'](), 4)}         {inr(R.randint(5000, 40000) * 100, 'rs')}           {inr(R.randint(500, 4000) * 100, 'rs')}
{mask(b['acct'](), 4)}         {inr(R.randint(5000, 40000) * 100, 'rs')}           Rs. 0.00

This certificate is issued for income tax purposes.

{b['name']}"""
    return neg('fneg_interest_cert', 'IN', ['certificate'], f"{b['short']} <statements@{b['domain']}>",
               'Interest certificate', body, at)


def g_tds_cert():
    b = pick_bank(['psu', 'pvt'])
    d, at = recv('IN')
    body = f"""Form 16A - TDS Certificate (Q2 FY 2026-27)

Deductor: {b['name']}
TAN: {al(4)}{dg(5)}{al(1)}
Amount paid/credited (interest on time deposits): {inr(R.randint(10000, 90000) * 100, 'rs')}
Tax deducted: {inr(R.randint(1000, 9000) * 100, 'rs')}

The certificate is password protected (your PAN in capitals).
Attachment: Form16A_Q2.pdf"""
    return neg('fneg_tds_cert', 'IN', ['tax'], f"{b['short']} <tds@{b['domain']}>",
               'Form 16A for Q2', body, at)


def g_15g():
    b = pick_bank(['psu', 'coop', 'sfb'])
    d, at = recv('IN')
    body = f"""Submit Form 15G/15H to avoid TDS on your deposits

If your total income is below the taxable limit, submit Form 15G (below 60) or Form 15H (senior citizens) for FY 2027-28 by {fdate(dt.date(2027, 4, 30), 'dmy')}. TDS at 10% applies on deposit interest above Rs 50,000 a year (Rs 1,00,000 for senior citizens).

{b['name']}"""
    return neg('fneg_15g', 'IN', ['tax'], f"{b['short']} <alerts@{b['domain']}>",
               'Form 15G/15H reminder', body, at)


def g_ncd():
    d, at = recv('IN')
    co = R.choice(['Muthoot Finance', 'IIFL Finance', 'Edelweiss Financial Services', 'Indiabulls Housing'])
    body = f"""Allotment of Secured Redeemable Non-Convertible Debentures

Dear Investor, you have been allotted {R.randint(10, 200)} NCDs of face value Rs 1,000 each in the public issue of {co} Limited.

Series: IV  |  Coupon: {R.choice(['9.00', '9.25', '9.75'])}% p.a. payable monthly  |  Tenor: 36 months
Deemed date of allotment: {fdate(d - days(3), 'dmy')}
The NCDs will be credited to your demat account.

Registrar to the Issue"""
    return neg('fneg_ncd', 'IN', ['ncd'], 'Registrar <ncd@registrar.example>',
               'NCD allotment advice', body, at)


def g_secured_card():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'sfb', 'pvt'] if c == 'IN' else 'uae')
    d, at = recv(c)
    amt = 'Rs 20,000' if c == 'IN' else 'AED 5,000'
    body = f"""Get a credit card against your fixed deposit!

No income proof needed. Open an FD of {amt} or more and get a credit card with a limit of up to 90% of the deposit. Your FD keeps earning interest.

{b['name']}"""
    return neg('fneg_secured_card', c, ['card_offer'], f"{b['short']} <offers@{b['domain']}>",
               'Credit card against FD', body, at)


def g_otp():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'pvt', 'sfb'] if c == 'IN' else 'uae')
    d, at = recv(c)
    amt = fmt_money(R.choice([100000, 50000]) * 100, bank_cur(b))
    body = f"{dz(6)} is the OTP to book a Fixed Deposit of {amt}. Valid for 5 mins. Never share your OTP. -{b['short']}"
    return neg('fneg_otp', c, ['otp', 'sms_style'], f"{b['short']} <otp@{b['domain']}>",
               'OTP for FD booking', body, at)


def g_booking_failed():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'pvt', 'sfb'] if c == 'IN' else 'uae')
    d, at = recv(c)
    amt = fmt_money(R.choice([100000, 25000]) * 100, bank_cur(b))
    body = f"""We could not open your fixed deposit

Your request of {fdate(d, 'dmy')} to open a fixed deposit of {amt} could not be completed due to a technical error. The amount has been reversed to your account. Please try again.

{b['name']}"""
    return neg('fneg_booking_failed', c, ['failed'], f"{b['short']} <alerts@{b['domain']}>",
               'FD request unsuccessful', body, at)


def g_sukuk():
    d, at = recv('AE')
    b = pick_bank('uae', islamic=True)
    body = f"""Sukuk subscription confirmation

Issuer: {R.choice(['Government of Sharjah', 'DP World Crescent', 'Aldar Investment Properties'])} Sukuk
Nominal amount: USD 200,000
Profit rate: {R.choice(['4.75', '5.125', '5.50'])}% p.a., paid semi-annually
Maturity: {fdate(dt.date(2031, 3, R.randint(1, 28)), 'dmony_sp')}
Settlement amount debited: AED {R.randint(730, 740)},{dz(3)}.00

{b['name']} Wealth Management"""
    return neg('fneg_sukuk', 'AE', ['sukuk', 'two_currencies'], f"{b['short']} Wealth <wealth@{b['domain']}>",
               'Sukuk subscription confirmation', body, at)


def g_fmp():
    d, at = recv('IN')
    body = f"""Allotment confirmation: {R.choice(['SBI', 'HDFC', 'ICICI Prudential'])} Fixed Maturity Plan Series {R.randint(40, 90)} (1100 days)

Amount invested: Rs 2,00,000.00
Units allotted: 20,000.000 at NAV Rs 10.0000
Maturity date: {fdate(d + days(1100), 'dmy')}

Mutual fund investments are subject to market risks."""
    return neg('fneg_fmp', 'IN', ['mutual_fund'], 'CAMS <donotreply@camsonline.com>',
               'FMP allotment', body, at)


def g_senior_ad():
    b = pick_bank(['sfb', 'psu'])
    d, at = recv('IN')
    body = f"""Special for senior citizens: earn up to {R.choice(['8.75', '9.10', '8.60'])}% on our 1000 day fixed deposit!

Example: Rs 5,00,000 invested today grows to Rs {R.randint(6, 6)},{R.randint(20, 40)},{R.randint(100, 999)} on maturity.

Visit your nearest branch or book online. {b['name']}"""
    return neg('fneg_senior_ad', 'IN', ['marketing'], f"{b['short']} <offers@{b['domain']}>",
               'Higher rates for senior citizens', body, at)


def g_nre_account():
    b = pick_bank(['psu', 'pvt'])
    d, at = recv('AE')
    body = f"""Welcome! Your NRE Savings Account {mask(b['acct'](), 4)} is now active.

Next step: open an NRE Fixed Deposit online to earn up to 7.25% tax free interest in India.

{b['name']}"""
    return neg('fneg_nre_account', 'IN', ['account_opening'], f"{b['short']} NRI <nri@{b['domain']}>",
               'Your NRE account is active', body, at)


def g_sgb_interest():
    d, at = recv('IN')
    body = f"""Interest on Sovereign Gold Bond 2.50% SGB {R.choice(['2028 Series II', '2030 Series IV'])} of Rs {R.randint(800, 4000)}.{dz(2)} has been credited to your account on {fdate(d, 'dmy')}. Units held: {R.randint(5, 40)} grams.

Reserve Bank of India / Receiving Office"""
    return neg('fneg_sgb_interest', 'IN', ['sgb'], 'SGB <sgb@bank.example>',
               'SGB interest credited', body, at)


def g_ssy():
    b = pick_bank('psu')
    d, at = recv('IN')
    body = f"Deposit of Rs 12,500.00 received in Sukanya Samriddhi Account XX{dg(4)} on {fdate(d, 'dmy')}. Balance Rs {R.randint(1, 4)},{R.randint(10, 99)},{R.randint(100, 999)}.00. -{b['short']}"
    return neg('fneg_ssy', 'IN', ['small_savings', 'sms_style'], f"{b['short']} <alerts@{b['domain']}>",
               'SSY deposit received', body, at)


def g_ppf():
    b = pick_bank('psu')
    d, at = recv('IN')
    body = f"""Public Provident Fund deposit confirmation

PPF Account: {mask(b['acct'](), 4)}
Amount deposited: Rs 1,50,000.00
Date: {fdate(d, 'dmy')}
Current rate of interest: 7.10% p.a.
Account matures on: {fdate(dt.date(2034, 3, 31), 'dmy')}

{b['name']}"""
    return neg('fneg_ppf', 'IN', ['small_savings'], f"{b['short']} <alerts@{b['domain']}>",
               'PPF deposit confirmation', body, at)


def g_dicgc():
    b = pick_bank(['coop', 'sfb'])
    d, at = recv('IN')
    body = f"""Your deposits are insured

All deposits with {b['name']} (savings, current, fixed and recurring) are insured by the Deposit Insurance and Credit Guarantee Corporation up to Rs 5,00,000 per depositor, including principal and interest."""
    return neg('fneg_dicgc', 'IN', ['awareness'], f"{b['short']} <info@{b['domain']}>",
               'Deposit insurance information', body, at)


def g_savings_rate():
    b = pick_bank('uae')
    d, at = recv('AE')
    body = f"""Important: from {fdate(d + days(30), 'dmy')} the interest rate on your savings account changes from 1.50% to 1.25% p.a. Fixed deposit rates are not affected.

{b['name']}"""
    return neg('fneg_savings_rate', 'AE', ['rate_change'], f"{b['short']} <notices@{b['domain']}>",
               'Savings rate change', body, at)


def g_security_deposit():
    d, at = recv('AE')
    kind = R.choice(['dewa', 'landlord', 'hotel'])
    if kind == 'dewa':
        body = f"""Dear Customer,

Your DEWA account {dg(10)} has been closed. The security deposit of AED {R.choice(['2,000', '4,000'])}.00, less the final bill of AED {R.randint(150, 600)}.40, will be refunded to your card within 7 working days.

Dubai Electricity and Water Authority"""
        frm, subj = 'DEWA <noreply@dewa.gov.ae>', 'Security deposit refund'
    elif kind == 'landlord':
        body = f"""Hi,

Following the move-out inspection on {fdate(d - days(2), 'dmy')}, we will return your security deposit of AED {R.choice(['5,000', '7,500', '10,000'])} minus AED 650 for repainting. The cheque will be ready for collection on {fdate(d + days(5), 'dmy')}.

Property Management"""
        frm, subj = 'Property Management <leasing@realestate.example>', 'Your deposit'
    else:
        body = f"""Your stay is confirmed.

Check-in {fdate(d + days(10), 'dmony_sp')}, 3 nights. A refundable deposit of AED 500 per night will be held on your card at check-in and released within 14 days after check-out.

Reservation {dg(8)}"""
        frm, subj = 'Reservations <stay@hotel.example>', 'Reservation confirmed'
    return neg('fneg_security_deposit', 'AE', ['not_a_bank_deposit'], frm, subj, body, at)


def g_newsletter_illustration():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'sfb', 'pvt'] if c == 'IN' else 'uae')
    d, at = recv(c)
    if c == 'IN':
        ill = 'Rs 1,00,000 in a 5 year FD at 7.00% becomes Rs 1,41,478'
    else:
        ill = 'AED 100,000 in a 12 month deposit at 4.00% earns AED 4,000'
    body = f"""Money Wise | December edition

Laddering your deposits: split your savings into deposits that mature every few months, so you always have cash coming due.

Illustration: {ill} on maturity.

Also inside: how to update your nominee online.

{b['name']}"""
    return neg('fneg_newsletter_illustration', c, ['newsletter', 'illustration'],
               f"{b['short']} <newsletter@{b['domain']}>", 'Money Wise: deposit laddering', body, at)


def g_nomination():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'coop'] if c == 'IN' else 'uae')
    d, at = recv(c)
    acct = b['acct']()
    body = f"""Nomination updated

The nomination for your fixed deposit {acct} has been updated as requested on {fdate(d, 'dmy')}. Nominee: {person()} (relationship: {R.choice(['spouse', 'son', 'daughter', 'mother'])}).

{b['name']}"""
    return neg('fneg_nomination', c, ['service_request', 'fd_number'],
               f"{b['short']} <service@{b['domain']}>", 'Nomination updated', body, at)


def g_lien():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'pvt'] if c == 'IN' else 'uae')
    d, at = recv(c)
    acct = b['acct']()
    p = (R.choice([200000, 500000]) if c == 'IN' else R.choice([50000, 100000])) * 100
    body = f"""Lien marked

A lien of {fmt_money(p, bank_cur(b))} has been marked on your fixed deposit {acct} on {fdate(d, 'dmy')} as security for your overdraft facility. The deposit cannot be withdrawn until the lien is removed.

{b['name']}"""
    return neg('fneg_lien', c, ['lien', 'fd_number'], f"{b['short']} <alerts@{b['domain']}>",
               'Lien marked on deposit', body, at)


def g_fd_interest_payout():
    b = pick_bank(['psu', 'sfb', 'nbfc'])
    d, at = recv('IN')
    acct = b['acct']()
    body = f"Monthly interest of {inr(R.randint(800, 6000) * 100, 'rs')} on your FD {mask(acct, 4)} has been credited to your savings account on {fdate(d, 'dmy')}. -{b['short']}"
    return neg('fneg_fd_interest_payout', 'IN', ['interest_payout', 'sms_style'],
               f"{b['short']} <alerts@{b['domain']}>", 'FD interest credited', body, at)


def g_statement_summary():
    c = R.choice(['IN', 'AE'])
    b = pick_bank(['psu', 'pvt'] if c == 'IN' else 'uae')
    d, at = recv(c)
    cur = bank_cur(b)
    rows = []
    for _ in range(3):
        p = (R.choice([100000, 200000, 300000]) if cur == 'INR' else R.choice([20000, 50000])) * 100
        rows.append(f"{mask(b['acct'](), 4)}  {fmt_money(p, cur):>18}  {R.choice([350, 675, 710]) / 100:.2f}%  {fdate(d + days(R.randint(30, 500)), 'dmy')}")
    body = f"""Your deposits at a glance (as on {fdate(d, 'dmy')})

Deposit no.       Principal          Rate    Maturity
{chr(10).join(rows)}

This is a summary for your information only.

{b['name']}"""
    return neg('fneg_statement_summary', c, ['summary', 'many_deposits'],
               f"{b['short']} <statements@{b['domain']}>", 'Your deposit summary', body, at)


def g_loan_emi():
    b = pick_bank(['psu', 'nbfc'])
    d, at = recv('IN')
    body = f"""EMI reminder: Rs {R.randint(5, 40)},{R.randint(100, 999)} for your Car Loan {mask(b['acct'](), 4)} is due on {fdate(d + days(R.randint(3, 15)), 'dmy')}. Rate of interest 9.15% p.a. Tenure remaining 31 months.

{b['name']}"""
    return neg('fneg_loan_emi', 'IN', ['loan'], f"{b['short']} <loans@{b['domain']}>",
               'EMI reminder', body, at)


def g_debt_fund():
    d, at = recv('IN')
    body = f"""SIP instalment processed

Scheme: {R.choice(['Axis Corporate Bond Fund', 'HDFC Banking and PSU Debt Fund', 'Kotak Gilt Fund'])} - Direct Growth
Amount: Rs 10,000.00
NAV: {R.randint(20, 60)}.{dz(4)}  Units: {R.randint(100, 400)}.{dz(3)}
Date: {fdate(d, 'dmy')}

KFin Technologies"""
    return neg('fneg_debt_fund', 'IN', ['mutual_fund'], 'KFintech <noreply@kfintech.com>',
               'SIP processed', body, at)


def g_corporate_ad():
    b = pick_bank('nbfc')
    d, at = recv('IN')
    body = f"""Earn up to {R.choice(['8.60', '8.85', '9.10'])}% p.a. with {b['short']} Fixed Deposits

CRISIL AAA rated. Invest from Rs 15,000. Tenure 12 to 60 months.

Example: invest Rs 2,00,000 for 36 months and receive Rs 2,{R.randint(50, 60)},{R.randint(100, 999)} at maturity.

Book now: no branch visit needed. {b['name']}"""
    return neg('fneg_corporate_ad', 'IN', ['marketing'], f"{b['short']} <offers@{b['domain']}>",
               'Higher returns with our FD', body, at)


DEP_NEG = [
    (g_rate_card, 3), (g_calculator, 3), (g_loan_against_fd, 2), (g_rd, 2),
    (g_sb_interest, 2), (g_interest_cert, 2), (g_tds_cert, 2), (g_15g, 2), (g_ncd, 2),
    (g_secured_card, 2), (g_otp, 2), (g_booking_failed, 2), (g_sukuk, 2), (g_fmp, 1),
    (g_senior_ad, 2), (g_nre_account, 1), (g_sgb_interest, 1), (g_ssy, 1), (g_ppf, 1),
    (g_dicgc, 1), (g_savings_rate, 1), (g_security_deposit, 3),
    (g_newsletter_illustration, 2), (g_nomination, 2), (g_lien, 2),
    (g_fd_interest_payout, 2), (g_statement_summary, 2), (g_loan_emi, 1),
    (g_debt_fund, 1), (g_corporate_ad, 2),
]


# ======================================================= depository CAS

def isin(prefix, fill):
    body = prefix + fill
    assert len(body) == 11, body
    digits = ''.join(str(int(ch, 36)) for ch in body)
    total = 0
    for k, ch in enumerate(reversed(digits)):
        v = int(ch)
        if k % 2 == 0:
            v *= 2
        total += v // 10 + v % 10
    return body + str((10 - total % 10) % 10)


def eq_isin():
    return isin('INE', dg(3) + al(1) + '01' + dz(2))


def mf_isin():
    return isin('INF', dg(3) + al(1) + '01' + al(1) + dz(1))


def ncd_isin():
    return isin('INE', dg(3) + al(1) + '07' + dz(2))


def gsec_isin():
    return isin('IN0020', dz(5))


def sdl_isin():
    return isin('IN2220', dz(5))


def tbill_isin():
    return isin('IN0020', '26X' + dz(2))


def money(minor):
    r, p = divmod(minor, 100)
    return f'{ind_group(r)}.{p:02d}'


def price(p):
    return money(p)


EQ_NAMES = ['KONKAN AGRO FOODS LIMITED', 'DECCAN POLYMERS LIMITED',
            'MALABAR CERAMICS LTD', 'NILGIRI SOFTWARE LIMITED',
            'SAHYADRI CABLES LIMITED', 'GODAVARI CHEMICALS LTD',
            'VINDHYA MOTORS LIMITED', 'ARAVALI CEMENT LTD',
            'KAVERI TEXTILES LIMITED', 'NARMADA HOTELS LIMITED']
MF_NAMES = ['Sahyadri Flexi Cap Fund - Direct Plan - Growth',
            'Coastal Large & Mid Cap Fund - Direct Growth',
            'Plateau Corporate Bond Fund - Direct Growth',
            'Monsoon Short Duration Fund - Regular Growth',
            'Ghats Liquid Fund - Direct Growth']


def eq_rows(n):
    names = R.sample(EQ_NAMES, n)
    out = []
    for nm in names:
        q = R.randint(5, 400)
        px = R.randint(4000, 450000)
        out.append(dict(isin=eq_isin(), name=nm, sym=re.sub('[^A-Z]', '', nm)[:8],
                        q=q, px=px, val=q * px))
    return out


def mf_rows(n):
    out = []
    for nm in R.sample(MF_NAMES, n):
        units_milli = R.randint(50000, 9000000)
        nav = R.randint(1500, 30000)
        out.append(dict(isin=mf_isin(), name=nm, folio=dg(8) + '/' + dz(2),
                        units=units_milli / 1000, nav=nav,
                        val=round(units_milli * nav / 1000)))
    return out


def hold(isin_, sec, units, val, **kw):
    h = {'isin': isin_, 'security': sec, 'units': units, 'value_minor': val}
    h.update({k: v for k, v in kw.items() if v is not None})
    return h


def cas_1():
    eqs, mfs = eq_rows(4), mf_rows(2)
    ncd = dict(isin=ncd_isin(), name='KERALA INFRA FINANCE LIMITED SR II SECURED NCD',
               cpn=890, mat=dt.date(2029, 6, 15), fv=100000, q=75, px=101240)
    gs = dict(isin=gsec_isin(), name='GOVERNMENT OF INDIA LOAN 7.26% 2033', cpn=726,
              mat=dt.date(2033, 8, 22), fv=10000, q=500, px=10185)
    sgb = dict(isin=gsec_isin(), name='SOVEREIGN GOLD BOND 2.50% 2030 SERIES IV', cpn=250,
               issue=dt.date(2022, 11, 25), mat=dt.date(2030, 11, 25), q=12, px=1243600)
    lines = [
        'NSDL',
        'National Securities Depository Limited',
        'CONSOLIDATED ACCOUNT STATEMENT',
        'Statement for the period from 01-Nov-2026 to 30-Nov-2026',
        '',
        f'CAS ID : NS{dg(8)}',
        f'{person().upper()}',
        f'{R.randint(10, 99)} HILL VIEW SOCIETY, KOTHRUD, PUNE 411038',
        '',
        'YOUR DEMAT ACCOUNT AND MUTUAL FUND FOLIOS',
        '',
        f'NSDL Demat Account  DP Name: PLATEAU SECURITIES PRIVATE LIMITED  DP ID: IN30{dg(4)}  Client ID: {dg(8)}',
        '',
        'Holdings as on 30-Nov-2026',
        '',
        'Equities (E)',
        'ISIN           Stock Symbol  Company Name                     Face Value (Rs.)  No. of Shares  Market Price (Rs.)  Value (Rs.)',
    ]
    for e in eqs:
        lines.append(f"{e['isin']}  {e['sym']:<12}  {e['name']:<32} {'1.00':>16}  {e['q']:>13}  {price(e['px']):>18}  {money(e['val']):>12}")
    lines.append(f"{'Sub Total':<100}{money(sum(e['val'] for e in eqs)):>12}")
    lines += [
        '',
        'Corporate Bonds (C)',
        'ISIN           Security                                          Coupon (%)  Maturity Date  Face Value (Rs.)  No. of Bonds  Market Price (Rs.)  Value (Rs.)',
        f"{ncd['isin']}  {ncd['name']:<48}  {ncd['cpn'] / 100:>10.2f}  {fdate(ncd['mat'], 'dmony'):>13}  {money(ncd['fv']):>16}  {ncd['q']:>12}  {price(ncd['px']):>18}  {money(ncd['q'] * ncd['px']):>12}",
        '',
        'Government Securities (G)',
        'ISIN           Security                              Coupon (%)  Maturity Date  Face Value (Rs.)  Quantity  Market Price (Rs.)  Value (Rs.)',
        f"{gs['isin']}  {gs['name']:<36}  {gs['cpn'] / 100:>10.2f}  {fdate(gs['mat'], 'dmony'):>13}  {money(gs['fv']):>16}  {gs['q']:>8}  {price(gs['px']):>18}  {money(gs['q'] * gs['px']):>12}",
        '',
        'Sovereign Gold Bonds (SGB)',
        'ISIN           Security                                  Interest (%)  Issue Date   Redemption Date  Units (grams)  Price per gram (Rs.)  Value (Rs.)',
        f"{sgb['isin']}  {sgb['name']:<40}  {sgb['cpn'] / 100:>12.2f}  {fdate(sgb['issue'], 'dmony')}  {fdate(sgb['mat'], 'dmony'):>15}  {sgb['q']:>13}  {price(sgb['px']):>20}  {money(sgb['q'] * sgb['px']):>12}",
        '',
        'Mutual Fund Folios (F)',
        'ISIN           Scheme Name                                       Folio No.      Closing Units   NAV (Rs.)   Value (Rs.)',
    ]
    for m in mfs:
        lines.append(f"{m['isin']}  {m['name']:<48}  {m['folio']:<13}  {m['units']:>13.3f}  {price(m['nav']):>10}  {money(m['val']):>12}")
    tot = sum(e['val'] for e in eqs) + ncd['q'] * ncd['px'] + gs['q'] * gs['px'] + sgb['q'] * sgb['px'] + sum(m['val'] for m in mfs)
    lines += ['', f"Grand Total{'':<89}{money(tot):>12}", '',
              'Note: Market value of debt instruments is based on the last traded price or the price provided by the valuation agency.',
              'This statement is generated by NSDL. In case of any discrepancy please contact your Depository Participant.']
    holdings = [
        hold(ncd['isin'], 'corporateBond', ncd['q'], ncd['q'] * ncd['px'], coupon_bps=ncd['cpn'],
             face_value_minor=ncd['fv'], matures_on=ncd['mat'].isoformat()),
        hold(gs['isin'], 'government', gs['q'], gs['q'] * gs['px'], coupon_bps=gs['cpn'],
             face_value_minor=gs['fv'], matures_on=gs['mat'].isoformat()),
        hold(sgb['isin'], 'goldBond', sgb['q'], sgb['q'] * sgb['px'], coupon_bps=sgb['cpn'],
             matures_on=sgb['mat'].isoformat()),
    ]
    return ('cas7_01_nsdl_sections', 'nsdl', '2026-11-30', len(eqs), len(mfs),
            ['nsdl', 'section_tables', 'sgb_issue_and_redemption_dates', 'bond_fund_skipped'],
            '\n'.join(lines) + '\n', holdings)


def cas_2():
    eqs = eq_rows(3)
    etf = dict(isin=mf_isin(), name='COASTAL NIFTY 50 ETF', q=R.randint(50, 900), px=R.randint(2000, 30000))
    sgb = dict(isin=gsec_isin(), name='2.50%GOLDBONDS2031SR-VI', q=20, px=1251000, cpn=250, yr=2031)
    gs = dict(isin=gsec_isin(), name='GOI 7.18% 2033 GS', q=300, px=10062, cpn=718, yr=2033)
    ncd1 = dict(isin=ncd_isin(), name='SHREE NIDHI FIN SR-B 9.35% NCD MAT 26/08/2028 FV RS 1000',
                q=120, px=100510, cpn=935, mat=dt.date(2028, 8, 26), fv=100000)
    ncd2 = dict(isin=ncd_isin(), name='VARADA HOUSING 10.10% SEC NCD 2027 FV 1 LAKH',
                q=2, px=10031500, cpn=1010, yr=2027, fv=10000000)
    tb = dict(isin=tbill_isin(), name='364 DAY T-BILL 18JUN2027', q=100, px=9662,
              mat=dt.date(2027, 6, 18))
    rows = [(e['isin'], e['name'] + ' - EQ', e['q'], e['px']) for e in eqs]
    rows += [(etf['isin'], etf['name'], etf['q'], etf['px'])]
    debt = [sgb, gs, ncd1, ncd2, tb]
    rows += [(x['isin'], x['name'], x['q'], x['px']) for x in debt]
    R.shuffle(rows)
    lines = [
        'Central Depository Services (India) Limited',
        'CONSOLIDATED ACCOUNT STATEMENT (CAS)',
        f'STATEMENT PERIOD : 01-11-2026 TO 30-11-2026',
        '',
        f'NAME : {person().upper()}',
        f'BO ID : 1208{dz(12)}        DP : COASTAL BROKING LTD',
        '',
        'HOLDING STATEMENT AS ON 30-11-2026',
        '',
        'ISIN          SECURITY                                                   CURR. BAL     FREE BAL   PLEDGE BAL   RATE (RS)       VALUE (RS)',
    ]
    for isn, nm, q, px in rows:
        lines.append(f'{isn}  {nm:<56}  {q:>10.3f}   {q:>10.3f}   {0:>10.3f}   {price(px):>10}   {money(q * px):>14}')
    tot = sum(q * px for _, _, q, px in rows)
    lines += [f"{'PORTFOLIO VALUE':<116}{money(tot):>14}", '',
              'RATE: closing price on the last trading day of the period. Bonds and government securities are valued at the last traded price where available.']
    holdings = [
        hold(sgb['isin'], 'goldBond', sgb['q'], sgb['q'] * sgb['px'], coupon_bps=250, maturity_year=2031),
        hold(gs['isin'], 'government', gs['q'], gs['q'] * gs['px'], coupon_bps=718, maturity_year=2033),
        hold(ncd1['isin'], 'corporateBond', ncd1['q'], ncd1['q'] * ncd1['px'], coupon_bps=935,
             face_value_minor=ncd1['fv'], matures_on=ncd1['mat'].isoformat()),
        hold(ncd2['isin'], 'corporateBond', ncd2['q'], ncd2['q'] * ncd2['px'], coupon_bps=1010,
             face_value_minor=ncd2['fv'], maturity_year=2027),
        hold(tb['isin'], 'government', tb['q'], tb['q'] * tb['px'], matures_on=tb['mat'].isoformat()),
    ]
    return ('cas7_02_cdsl_encoded_names', 'cdsl', '2026-11-30', len(eqs), 1,
            ['cdsl', 'encoded_names', 'tbill', 'face_value_in_words', 'etf_skipped'],
            '\n'.join(lines) + '\n', holdings)


def cas_3():
    eqs, mfs = eq_rows(5), mf_rows(3)
    lines = [
        'NSDL CONSOLIDATED ACCOUNT STATEMENT',
        'For the month of October 2026 (01-Oct-2026 to 31-Oct-2026)',
        '',
        f'{person().upper()}',
        f'PAN: XXXXX{dg(4)}X',
        '',
        'Summary  (as on 31-Oct-2026)',
        f'NSDL Demat Account   No. of ISINs: {len(eqs)}   Value: Rs. {money(sum(e["val"] for e in eqs))}',
        f'Mutual Fund Folios   No. of Folios: {len(mfs)}   Value: Rs. {money(sum(m["val"] for m in mfs))}',
        '',
        f'DP Name: NILGIRI CAPITAL MARKETS LIMITED   DP ID: IN30{dg(4)}   Client ID: {dg(8)}',
        '',
        'Equities (E)',
        'ISIN | Company Name | Face Value | No. of Shares | Market Price (Rs.) | Value (Rs.)',
    ]
    for e in eqs:
        lines.append(f"{e['isin']} | {e['name']} | 10.00 | {e['q']} | {price(e['px'])} | {money(e['val'])}")
    lines += ['', 'Mutual Fund Folios (F)', 'ISIN | Scheme | Folio | Units | NAV (Rs.) | Value (Rs.)']
    for m in mfs:
        lines.append(f"{m['isin']} | {m['name']} | {m['folio']} | {m['units']:.3f} | {price(m['nav'])} | {money(m['val'])}")
    lines += ['', 'You do not hold any debt securities in this account.', '']
    return ('cas7_03_nsdl_equity_only', 'nsdl', '2026-10-31', len(eqs), len(mfs),
            ['nsdl', 'equity_only', 'pipe_columns', 'bond_fund_skipped'],
            '\n'.join(lines) + '\n', [])


def cas_4():
    trick = ['SOVEREIGN PHARMA LIMITED', 'GILT EDGE INFRASTRUCTURE LTD',
             'TREASURY TRADE FINSERV LIMITED', 'BOND STREET HOSPITALITY LTD',
             'PERPETUAL TEXTILE MILLS LIMITED', 'DEBTFREE AGRITECH LIMITED']
    eqs = []
    for nm in trick:
        q, px = R.randint(10, 500), R.randint(2000, 90000)
        eqs.append((eq_isin(), nm, q, px))
    etfs = [(mf_isin(), 'BHARAT BOND ETF - APRIL 2030', R.randint(100, 900), R.randint(120000, 150000)),
            (mf_isin(), 'COASTAL ETF 10 YEAR GILT', R.randint(100, 900), R.randint(20000, 30000))]
    sdl = dict(isin=sdl_isin(), name='7.45% MAHARASHTRA SDL 2036', q=400, px=10214, cpn=745, yr=2036)
    tf = dict(isin=ncd_isin(), name='NHAI 7.35% TAX FREE BOND 11JAN2031', q=60, px=106050,
              cpn=735, mat=dt.date(2031, 1, 11), fv=100000)
    lines = [
        'CDSL - Central Depository Services (India) Ltd.',
        'Consolidated Account Statement for the period 01/11/2026 to 30/11/2026',
        '',
        f'{person().upper()}   BO ID: 1203{dz(12)}',
        '',
        'Statement of holdings as on 30/11/2026',
        '',
        'Sr  ISIN          Security Name                          Face Value  Balance    Closing Price   Market Value',
    ]
    allrows = [(i, n, q, p, '10.00') for i, n, q, p in eqs]
    allrows += [(i, n, q, p, '-') for i, n, q, p in etfs]
    allrows += [(sdl['isin'], sdl['name'], sdl['q'], sdl['px'], '100.00'),
                (tf['isin'], tf['name'], tf['q'], tf['px'], '1,000.00')]
    R.shuffle(allrows)
    for k, (i, n, q, p, fv) in enumerate(allrows, 1):
        lines.append(f'{k:<3} {i}  {n:<38} {fv:>10}  {q:>8}  {price(p):>14}  {money(q * p):>13}')
    lines += ['', f"Total{'':<91}{money(sum(q * p for _, _, q, p, _ in allrows)):>13}", '']
    holdings = [
        hold(sdl['isin'], 'government', sdl['q'], sdl['q'] * sdl['px'], coupon_bps=745,
             face_value_minor=10000, maturity_year=2036),
        hold(tf['isin'], 'corporateBond', tf['q'], tf['q'] * tf['px'], coupon_bps=735,
             face_value_minor=tf['fv'], matures_on=tf['mat'].isoformat()),
    ]
    return ('cas7_04_cdsl_debt_named_equities', 'cdsl', '2026-11-30', len(eqs), len(etfs),
            ['cdsl', 'debt_sounding_equity_names', 'bond_and_gilt_etfs', 'sdl', 'tax_free_bond'],
            '\n'.join(lines) + '\n', holdings)


def cas_5():
    eqs, mfs = eq_rows(2), mf_rows(1)
    at1 = dict(isin=ncd_isin(), name='STATE BANK OF INDIA SR III 7.55% BASEL III AT1 PERPETUAL BOND',
               q=2, px=10088000, cpn=755, fv=10000000)
    ncd = dict(isin=ncd_isin(), name='CHOLA HOMES FINANCE 7.75% NCD', q=120, px=103800, cpn=775,
               mat=dt.date(2030, 9, 12), fv=100000)
    sgb = dict(isin=gsec_isin(), name='SGB 2.50% 2021-22 SERIES I', q=8, px=1239000, cpn=250,
               mat=dt.date(2029, 5, 25))
    blocks = []
    k = 0

    def block(lines_):
        nonlocal k
        k += 1
        blocks.append(f'Holding {k}\n' + '\n'.join(lines_))

    for e in eqs:
        block([f"ISIN: {e['isin']}", f"Security name: {e['name']}", 'Type: Equity shares',
               f"Shares held: {e['q']}", f"Market price: Rs. {price(e['px'])}",
               f"Market value: Rs. {money(e['val'])}"])
    block([f"ISIN: {at1['isin']}", f"Security name: {at1['name']}", 'Type: Bond (perpetual, call option)',
           f"Coupon: {at1['cpn'] / 100:.2f}% p.a.", 'Maturity: Perpetual',
           f"Face value per unit: Rs. {money(at1['fv'])}", f"Units held: {at1['q']}",
           f"Market value: Rs. {money(at1['q'] * at1['px'])}"])
    block([f"ISIN: {ncd['isin']}", f"Security name: {ncd['name']}", 'Type: Corporate bond / debenture',
           f"Coupon: {ncd['cpn'] / 100:.2f}% p.a.", f"Maturity: {fdate(ncd['mat'], 'dmony')}",
           f"Face value per unit: Rs. {money(ncd['fv'])}", f"Units held: {ncd['q']}",
           f"Market value: Rs. {money(ncd['q'] * ncd['px'])}"])
    block([f"ISIN: {sgb['isin']}", f"Security name: {sgb['name']}", 'Type: Sovereign Gold Bond',
           f"Interest: {sgb['cpn'] / 100:.2f}% p.a. on issue price", f"Final redemption: {fdate(sgb['mat'], 'dmony')}",
           f"Units held: {sgb['q']} grams", f"Market value: Rs. {money(sgb['q'] * sgb['px'])}"])
    for m in mfs:
        block([f"ISIN: {m['isin']}", f"Security name: {m['name']}", 'Type: Mutual fund units',
               f"Units held: {m['units']:.3f}", f"NAV: Rs. {price(m['nav'])}",
               f"Market value: Rs. {money(m['val'])}"])
    text = ('NSDL Consolidated Account Statement (text version)\n'
            'Period: 01 November 2026 to 30 November 2026\n\n'
            f'Account holder: {person().upper()}\n'
            f'DP ID IN30{dg(4)}  Client ID {dg(8)}\n\n'
            'HOLDINGS AS ON 30 NOVEMBER 2026\n\n' + '\n\n'.join(blocks) + '\n\nEnd of statement\n')
    holdings = [
        hold(at1['isin'], 'corporateBond', at1['q'], at1['q'] * at1['px'], coupon_bps=755,
             face_value_minor=at1['fv'], perpetual=True),
        hold(ncd['isin'], 'corporateBond', ncd['q'], ncd['q'] * ncd['px'], coupon_bps=775,
             face_value_minor=ncd['fv'], matures_on=ncd['mat'].isoformat()),
        hold(sgb['isin'], 'goldBond', sgb['q'], sgb['q'] * sgb['px'], coupon_bps=250,
             matures_on=sgb['mat'].isoformat()),
    ]
    return ('cas7_05_nsdl_vertical_blocks', 'nsdl', '2026-11-30', len(eqs), len(mfs),
            ['nsdl', 'vertical_key_value', 'perpetual', 'long_date_words'], text, holdings)


def cas_6():
    eqs = eq_rows(3)
    gone = dict(isin=ncd_isin(), name='MARUTI LEASING 8.20% NCD 30NOV2026')
    gs = dict(isin=gsec_isin(), name='6.79% GS 2034', q=250, px=9874, cpn=679, mat=dt.date(2034, 10, 7))
    sdl = dict(isin=isin('IN1920', dz(5)), name='7.12% KARNATAKA SDL 2031', q=150, px=10105, cpn=712,
               mat=dt.date(2031, 3, 15))
    lines = [
        'CENTRAL DEPOSITORY SERVICES (INDIA) LIMITED',
        'CONSOLIDATED ACCOUNT STATEMENT',
        'FOR THE PERIOD 01-OCT-2026 TO 31-OCT-2026',
        '',
        f'BO ID: 1304{dz(12)}   NAME: {person().upper()}',
        '',
        'TRANSACTIONS DURING THE PERIOD',
        'DATE         ISIN          SECURITY                               DEBIT      CREDIT     BALANCE',
        f"05-OCT-2026  {eqs[0]['isin']}  {eqs[0]['name']:<37}  {'':>9}  {10:>9}  {eqs[0]['q']:>9}",
        f"31-OCT-2026  {gone['isin']}  {gone['name']:<37}  {50:>9}  {'':>9}  {0:>9}",
        '              (REDEMPTION ON MATURITY)',
        f"14-OCT-2026  {gs['isin']}  {gs['name']:<37}  {'':>9}  {50:>9}  {gs['q']:>9}",
        '',
        'HOLDINGS AS ON 31-OCT-2026',
        'ISIN          SECURITY                         COUPON   MATURITY      QTY        PRICE (RS)    VALUE (RS)',
    ]
    for e in eqs:
        lines.append(f"{e['isin']}  {e['name']:<31}  {'-':>6}   {'-':<11}  {e['q']:>8}  {price(e['px']):>12}  {money(e['val']):>12}")
    for x in (gs, sdl):
        lines.append(f"{x['isin']}  {x['name']:<31}  {x['cpn'] / 100:>5.2f}%  {fdate(x['mat'], 'dmon_up'):<11}  {x['q']:>8}  {price(x['px']):>12}  {money(x['q'] * x['px']):>12}")
    lines += ['', 'Securities with nil balance are not shown in holdings.', '']
    holdings = [
        hold(gs['isin'], 'government', gs['q'], gs['q'] * gs['px'], coupon_bps=679,
             matures_on=gs['mat'].isoformat()),
        hold(sdl['isin'], 'government', sdl['q'], sdl['q'] * sdl['px'], coupon_bps=712,
             matures_on=sdl['mat'].isoformat()),
    ]
    return ('cas7_06_cdsl_redeemed_in_transactions', 'cdsl', '2026-10-31', len(eqs), 0,
            ['cdsl', 'transactions_first', 'redeemed_bond_nil_balance', 'all_caps'],
            '\n'.join(lines) + '\n', holdings)


# ======================================================= main

# Label errors found after the first measurement (mail text never changes).
# id -> {expect key: new value}; a value of None removes the key.
LABEL_FIXES = {
    # The product name ("Senior Citizens Red Carpet Insurance Policy") does
    # not say health, and no other words in the mail name the kind.
    'ins7-026': {'policy_kind': None},
}


def build(specs, prefix):
    out = []
    for fn, n in specs:
        for _ in range(n):
            out.append(fn())
    R.shuffle(out)
    cases = []
    for k, c in enumerate(out, 1):
        cid = f'{prefix}-{k:03d}'
        c = {'id': cid, **c}
        fix = LABEL_FIXES.get(cid)
        if fix:
            for key, val in fix.items():
                if val is None:
                    c['expect'].pop(key, None)
                else:
                    c['expect'][key] = val
        cases.append(c)
    return cases


META = {
    'generator': 'tool/gen_fresh_heldout_7.py',
    'seed': SEED,
    'note': 'Seventh fresh held-out batch. Frozen before the first run. Do not tune the readers against it. Multi-policy mails (tag multi_policy) are labelled with the first policy only.',
}


def main():
    os.makedirs(os.path.join(OUT, 'cas'), exist_ok=True)
    ins = build(INS_POS + INS_NEG, 'ins7')
    dep = build(DEP_POS + DEP_NEG, 'dep7')
    with open(os.path.join(OUT, 'insurance.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'cases': ins}, f, indent=1, ensure_ascii=False)
        f.write('\n')
    with open(os.path.join(OUT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'cases': dep}, f, indent=1, ensure_ascii=False)
        f.write('\n')
    samples = []
    for fn in (cas_1, cas_2, cas_3, cas_4, cas_5, cas_6):
        sid, depo, sdate, neq, nmf, tags, text, holdings = fn()
        rel = f'cas/{sid}.txt'
        with open(os.path.join(OUT, rel), 'w', encoding='utf-8') as f:
            f.write(text)
        samples.append({'id': sid, 'depository': depo, 'statement_date': sdate,
                        'equities': neq, 'funds': nmf, 'tags': tags, 'file': rel,
                        'holdings': holdings})
    with open(os.path.join(OUT, 'cas_labels.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': META, 'samples': samples}, f, indent=1, ensure_ascii=False)
        f.write('\n')
    npos = sum(1 for c in ins if c['expect'])
    dpos = sum(1 for c in dep if c['expect'])
    print(f'insurance: {npos} positives, {len(ins) - npos} negatives')
    print(f'deposit: {dpos} positives, {len(dep) - dpos} negatives')
    print(f'cas: {len(samples)} statements, '
          f'{sum(len(s["holdings"]) for s in samples)} debt holdings')


if __name__ == '__main__':
    main()
