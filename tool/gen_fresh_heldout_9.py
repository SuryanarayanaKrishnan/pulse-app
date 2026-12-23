#!/usr/bin/env python3
"""Ninth fresh held-out batch for the wealth / insurance mail readers.

Writes test/fixtures/fresh_heldout_9/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt}.

Written without reading the readers (lib/core/engine/insurance_mail.dart,
deposit_mail.dart, deposit_banks.dart, depository_cas.dart,
mail_wealth.dart), their tests, any earlier held-out generator or any
held-out fixture text. Only the label field names and enum wire values were
taken from batch 8's labels and harness header.

Every person, policy, deposit, account, ISIN holding and amount here is
made up. Brand names are used only so each mail reads like what that kind of
sender really sends.

Batch 9 aims at real-world fidelity: each mail is written the way that
kind of UAE or Indian sender writes (insurers, takaful operators, TPAs,
brokers and aggregators, FD marketplaces, banks of every kind, NBFCs and
housing finance companies), with a realistic share of clean routine mails
and the hard negatives a real inbox holds.

Labels describe only what each mail's own words say (see the label
decisions in test/accuracy/fresh_heldout_9_test.dart).

Run from the repo root:  python3 tool/gen_fresh_heldout_9.py
"""

import datetime as dt
import json
import os
import random

SEED = 90261223
OUT = 'test/fixtures/fresh_heldout_9'
D = dt.date
R = random.Random(SEED)

# Label errors found after the first measurement are fixed here, never in
# the mail text: template name -> function(expect) -> expect.
LABEL_FIXES = {}

# --------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------

MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
          'August', 'September', 'October', 'November', 'December']
MON = [m[:3] for m in MONTHS]


def days(n):
    return dt.timedelta(days=n)


def add_months(d, n):
    y = d.year + (d.month - 1 + n) // 12
    m = (d.month - 1 + n) % 12 + 1
    last = [31, 29 if y % 4 == 0 and (y % 100 or y % 400 == 0) else 28, 31,
            30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
    return D(y, m, min(d.day, last))


def iso(d):
    return d.isoformat()


def ordn(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f"{n}{ {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th') }"


def f_mon(d):            # 14-Jan-2027
    return f'{d.day:02d}-{MON[d.month - 1]}-{d.year}'


def f_mon_sp(d):         # 14 Jan 2027
    return f'{d.day:02d} {MON[d.month - 1]} {d.year}'


def f_slash(d):          # 14/01/2027
    return f'{d.day:02d}/{d.month:02d}/{d.year}'


def f_dash(d):           # 14-01-2027
    return f'{d.day:02d}-{d.month:02d}-{d.year}'


def f_dot(d):            # 14.01.2027
    return f'{d.day:02d}.{d.month:02d}.{d.year}'


def f_long(d):           # 14 January 2027
    return f'{d.day} {MONTHS[d.month - 1]} {d.year}'


def f_us(d):             # January 14, 2027
    return f'{MONTHS[d.month - 1]} {d.day}, {d.year}'


def f_usshort(d):        # Jan 14, 2027
    return f'{MON[d.month - 1]} {d.day}, {d.year}'


def f_ord(d):            # 14th Jan 2027
    return f'{ordn(d.day)} {MON[d.month - 1]} {d.year}'


def f_ordlong(d):        # 14th January, 2027
    return f'{ordn(d.day)} {MONTHS[d.month - 1]}, {d.year}'


def f_mon2(d):           # 14-Jan-27
    return f'{d.day:02d}-{MON[d.month - 1]}-{d.year % 100:02d}'


def f_upper(d):          # 14-JAN-2027
    return f'{d.day:02d}-{MON[d.month - 1].upper()}-{d.year}'


def f_iso(d):
    return d.isoformat()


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
    return ','.join(parts) + ',' + last3


def inr(m, dec=True):
    """Indian grouping of a minor amount: 1,25,000.00"""
    s = ind_group(m // 100)
    return s + (f'.{m % 100:02d}' if dec else '')


def wes(m, dec=True):
    """Western grouping of a minor amount: 125,000.00"""
    s = f'{m // 100:,}'
    return s + (f'.{m % 100:02d}' if dec else '')


def plain(m):
    return f'{m // 100}.{m % 100:02d}'


def last4(ref):
    al = [c for c in ref if c.isalnum()]
    return ''.join(al[-4:]).upper()


def digits(r, n):
    return ''.join(str(r.randint(0, 9)) for _ in range(n - 1)) + \
        str(r.randint(1, 9))


def rdate(r, a, b):
    return a + days(r.randint(0, (b - a).days))


def recv(r, a=D(2026, 11, 24), b=D(2026, 12, 22), tz='+05:30', day=None):
    d = day or rdate(r, a, b)
    h, m = r.randint(6, 22), r.randint(0, 59)
    return d, f'{d.isoformat()}T{h:02d}:{m:02d}:00{tz}'


def amt(r, lo, hi, paise=True, step=1):
    """Random minor amount between lo and hi major units."""
    v = r.randint(lo // step, hi // step) * step * 100
    if paise:
        v += r.choice([0, 0, 0, 25, 50, 75, r.randint(1, 99)])
    return v


def gst(m, rate=18):
    return int(round(m * rate / 100))


IN_NAMES = ['Nikhil Varghese', 'Meera Pillai', 'Sneha Kulkarni', 'Arjun Nair',
            'Lakshmi Iyer', 'Deepa Rao', 'Vikram Joshi', 'Tanvi Desai',
            'Rahul Bhatia', 'Kavya Hegde', 'Sameer Kapoor', 'Neha Agarwal',
            'Joseph Mathew', 'Priya Raghavan', 'Ravi Shankar Pandey',
            'Shalini Bose', 'Aditya Kamath', 'Pooja Saxena', 'Harish Reddy',
            'Divya Menon', 'Siddharth Rao', 'Ananya Ghosh', 'Manoj Thampi',
            'Ritu Malhotra', 'Gautam Shetty', 'Swati Deshpande',
            'Karthik Subramaniam', 'Nisha Chacko', 'Varun Sethi',
            'Bhavna Trivedi']
AE_NAMES = ['Omar Haddad', 'Farhan Qureshi', 'Imran Sheikh', 'Rania Khoury',
            'Nadia Farouk', 'Hassan Al Marzouqi', 'Sara Mansour',
            'Daniel Fernandes', 'Ahmed Saleh', 'Leena Abraham',
            'Yusuf Rahman', 'Grace Dsouza', 'Tariq Aziz', 'Mariam Nabil',
            'Kevin Pereira', 'Zainab Hussain', 'Rohit Malik', 'Anita Joseph']


def name(r, ae=False):
    return r.choice(AE_NAMES if ae else IN_NAMES)


def first(n):
    return n.split()[0]


def mask_mid(s, keep=4, ch='X'):
    return ch * (len(s) - keep) + s[-keep:]


CASES_INS = []
CASES_DEP = []


def case(source, country, frm, subject, body, tz, recv_iso, tags,
         expect=None, tpl=None):
    return dict(source=source, country=country, **{'from': frm},
                subject=subject, body=body.strip('\n') + '\n',
                received_at=recv_iso, tags=tags, expect=expect, _tpl=tpl)


IRDAI_FOOT = ('Insurance is the subject matter of solicitation. For more '
              'details on risk factors, terms and conditions, please read the '
              'policy wordings carefully before concluding a sale.')
UAE_VAT = 'VAT is charged at 5% as per UAE Federal Decree Law No. 8 of 2017.'

# ==========================================================================
# INSURANCE POSITIVES
# ==========================================================================

INS_POS = []


def ins_pos(source, n=1):
    def deco(f):
        INS_POS.append((source, f, n))
        return f
    return deco


# -------------------------------------------------------------- renewal_due

CARS_IN = ['Hyundai Creta SX', 'Maruti Suzuki Baleno Zeta', 'Tata Nexon XZ+',
           'Kia Seltos HTX', 'Honda City VX', 'Mahindra XUV700 AX5',
           'Toyota Innova Crysta GX', 'Maruti Suzuki Dzire VXI',
           'Skoda Slavia Style', 'MG Hector Sharp']
CARS_AE = ['Toyota Corolla 1.6 XLI', 'Nissan Patrol LE', 'Mitsubishi Pajero GLS',
           'Honda Accord LX', 'Kia Sportage GDI', 'Hyundai Tucson', 'Lexus ES 350',
           'Toyota Land Cruiser GXR', 'Nissan Altima SV', 'Mazda CX-5']


def reg_in(r):
    st = r.choice(['MH', 'KA', 'KL', 'TN', 'DL', 'GJ', 'TS', 'HR', 'WB'])
    return f"{st}{r.randint(1, 50):02d}{r.choice(['AB','DK','EV','FB','GR','CJ','MX','BN'])}{r.randint(1000, 9999)}"


def reg_ae(r):
    em = r.choice([('Dubai', 'DXB'), ('Abu Dhabi', 'AUH'), ('Sharjah', 'SHJ')])
    return f"{em[1]} {r.choice('ABCDEFGHJKLMNPQRS')} {r.randint(10000, 99999)}"


@ins_pos('renewal_due', 2)
def ren_icici_motor(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(9, 38))
    nm = name(r)
    pol = f'3001/{r.randint(200000000, 299999999)}/00/{r.randint(100, 999)}'
    reg = reg_in(r)
    base = amt(r, 8200, 17500)
    g = gst(base)
    tot = base + g
    idv = r.randint(390, 880) * 1000
    ncb = r.choice([20, 25, 35, 45, 50])
    body = f"""
Dear {nm},

Greetings from ICICI Lombard!

Your car insurance (Private Car Package Policy) for {reg} is expiring on {f_mon(exp)}. Renew on time to keep your No Claim Bonus of {ncb}% and to avoid a fresh inspection of your car.

Policy number      : {pol}
Vehicle            : {r.choice(CARS_IN)} | {reg}
Insured Declared Value (IDV) : Rs. {inr(idv * 100, False)}
Current NCB        : {ncb}%

Your renewal premium
Own damage premium          : Rs. {inr(base - base // 3)}
Liability premium           : Rs. {inr(base // 3)}
GST @ 18%                   : Rs. {inr(g)}
Total renewal premium       : Rs. {inr(tot)}

Renew now on the IL TakeCare app or at icicilombard.com/renew in under two minutes.

Driving without valid motor insurance is an offence under the Motor Vehicles Act, 1988.

Warm regards,
Team ICICI Lombard

ICICI Lombard General Insurance Company Limited, ICICI Lombard House, 414, Veer Savarkar Marg, Prabhadevi, Mumbai 400025. IRDAI Reg. No. 115. CIN: L67200MH2000PLC129408. Toll free 1800 2666.
{IRDAI_FOOT}
"""
    subj = r.choice([f'Your car insurance expires on {f_mon(exp)} | {reg}',
                     f'Renewal reminder: Policy {pol} for {reg}'])
    return case('renewal_due', 'IN',
                'ICICI Lombard <customersupport@icicilombard.com>', subj, body,
                '+05:30', ra, ['motor', 'renewal_word', 'gst_total'],
                dict(kind='renewal_due',
                     insurer='ICICI Lombard General Insurance Company Limited',
                     insurer_aliases=['icici lombard'], policy_kind='motor',
                     renews_on=iso(exp), premium_minor=tot, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 2)
def ren_star_floater(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(15, 45))
    nm = name(r)
    pol = f'P/{r.choice(["141113", "211200", "171100"])}/01/2026/{digits(r, 6)}'
    si = r.choice([500000, 1000000, 1500000, 2500000])
    si_words = {500000: '5 Lakh', 1000000: '10 Lakh', 1500000: '15 Lakh',
                2500000: '25 Lakh'}[si]
    members = [(nm, r.randint(36, 49), 'Self'),
               (r.choice(['Anitha', 'Rekha', 'Smitha', 'Geetha']) + ' ' + nm.split()[-1], r.randint(33, 46), 'Spouse'),
               (r.choice(['Aarav', 'Diya', 'Ishaan', 'Myra']) + ' ' + nm.split()[-1], r.randint(4, 14), 'Son' if r.random() < .5 else 'Daughter')]
    prem = [amt(r, 9000, 16000), amt(r, 8000, 14000), amt(r, 3500, 6000)]
    net = sum(prem)
    g = gst(net)
    tot = net + g
    rows = '\n'.join(f'{i + 1}. {m[0]:<24} {m[2]:<9} Age {m[1]:<3}  Rs. {inr(p)}'
                     for i, (m, p) in enumerate(zip(members, prem)))
    body = f"""
Dear {nm},

Your Star Health policy is due for renewal. We value your association with us and request you to renew the policy on or before the due date so that your waiting period benefits continue.

Policy Number   : {pol}
Product         : Family Health Optima Insurance Plan
Policy Type     : Floater
Sum Insured     : Rs. {si_words}
Renewal Due Date: {f_slash(exp)}

Member wise premium
{rows}

Net premium      : Rs. {inr(net)}
GST (18%)        : Rs. {inr(g)}
Total Premium    : Rs. {inr(tot)}

Please note: if the premium is not received by the due date, a grace period of 30 days is allowed, but claims arising in the break period are not payable.

Pay through Star Health app, www.starhealth.in, or your agent.

Star Health and Allied Insurance Co. Ltd.
Regd & Corporate Office: No.1, New Tank Street, Valluvar Kottam High Road, Nungambakkam, Chennai 600034. IRDAI Regn. No. 129. CIN: L66010TN2005PLC056649.
"""
    return case('renewal_due', 'IN',
                'Star Health Insurance <renewals@starhealth.in>',
                f'Renewal Notice - Policy No. {pol}', body, '+05:30', ra,
                ['health', 'per_member_total', 'si_words', 'renewal_word'],
                dict(kind='renewal_due',
                     insurer='Star Health and Allied Insurance Co. Ltd.',
                     insurer_aliases=['star health'], policy_kind='health',
                     renews_on=iso(exp), premium_minor=tot, currency='INR',
                     sum_insured_minor=si * 100, policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_lic_due(r):
    rd, ra = recv(r)
    due = rd + days(r.randint(5, 25))
    nm = name(r)
    pol = digits(r, 9)
    inst = amt(r, 6000, 26000, paise=False)
    tax = int(round(inst * 0.0225))
    tot = inst + tax
    mode = r.choice(['YLY', 'HLY', 'QLY'])
    body = f"""
LIFE INSURANCE CORPORATION OF INDIA
Premium Due Intimation

Dear Policyholder {nm.upper()},

The premium under your policy is falling due as per details below.

POLICY NO        : {pol}
PLAN / TERM      : 936 / 21  (LIC's Jeevan Labh - endowment plan)
MODE             : {mode}
DUE DATE         : {f_slash(due)}
INSTALMENT PREM  : Rs. {inr(inst)}
GST              : Rs. {inr(tax)}
TOTAL AMOUNT     : Rs. {inr(tot)}

You may pay the premium within the days of grace through LIC Customer Portal (www.licindia.in), LIC Pay Direct app, Paytm, net banking of select banks or at any LIC branch.

Please ignore this intimation if the premium has already been paid.

Senior Branch Manager
Branch Office 8{r.randint(10, 99)}, {r.choice(['Ernakulam', 'Thane', 'Pune', 'Mysuru', 'Kozhikode'])}

This is a system generated intimation and does not require signature.
"""
    return case('renewal_due', 'IN', 'LIC of India <noreply@licindia.com>',
                f'Premium due intimation for policy {pol}', body, '+05:30', ra,
                ['life', 'lic', 'all_caps_labels', 'gst_total'],
                dict(kind='renewal_due',
                     insurer='Life Insurance Corporation of India',
                     insurer_aliases=['lic', 'life insurance corporation'],
                     policy_kind='life_savings', renews_on=iso(due),
                     premium_minor=tot, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_hdfclife_grace(r):
    rd, ra = recv(r)
    due = rd - days(r.randint(8, 24))
    grace_end = due + days(30)
    nm = name(r)
    pol = digits(r, 8)
    prem = amt(r, 14000, 42000, paise=False)
    body = f"""
Dear {nm},

Your premium is overdue - your policy is in the grace period

We have not yet received the premium for your term insurance policy, HDFC Life Click 2 Protect Supreme.

Policy number          : {pol}
Premium due date       : {f_long(due)}
Premium amount         : Rs. {inr(prem, False)}
Grace period ends on   : {f_long(grace_end)}

Your life cover stays in force during the grace period. If the premium is not paid by {f_long(grace_end)}, the policy will lapse and your family will lose the protection.

Pay now: hdfclife.com/pay-premium or scan the QR code in the HDFC Life app.

Already paid? Please ignore this email.

Regards,
HDFC Life

HDFC Life Insurance Company Limited. CIN: L65110MH2000PLC128245. IRDAI Registration No. 101. Registered Office: Lodha Excelus, 13th Floor, Apollo Mills Compound, N.M. Joshi Marg, Mahalaxmi, Mumbai 400011.
BEWARE OF SPURIOUS / FRAUD PHONE CALLS! IRDAI is not involved in activities like selling insurance policies, announcing bonus or investment of premiums.
"""
    return case('renewal_due', 'IN', 'HDFC Life <service@hdfclife.com>',
                'Action needed: premium overdue for policy ' + pol, body,
                '+05:30', ra, ['life', 'grace', 'term'],
                dict(kind='renewal_due',
                     insurer='HDFC Life Insurance Company Limited',
                     insurer_aliases=['hdfc life'], policy_kind='life_term',
                     renews_on=iso(due), premium_minor=prem,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('renewal_due', 2)
def ren_sukoon_motor(r):
    rd, ra = recv(r, tz='+04:00')
    exp = rd + days(r.randint(10, 32))
    nm = name(r, True)
    pol = f'P/10/{rd.year}/MCP/{digits(r, 7)}'
    net = amt(r, 1400, 3600)
    vat = int(round(net * 0.05))
    tot = net + vat
    si = r.randint(38, 160) * 1000
    reg = reg_ae(r)
    body = f"""
Dear {nm},

Your Sukoon motor insurance is due for renewal

Thank you for insuring your vehicle with Sukoon. Your comprehensive motor policy is due for renewal on {f_slash(exp)}. We have prepared your renewal terms below.

Policy No.          : {pol}
Vehicle             : {r.choice(CARS_AE)}, Plate {reg}
Cover               : Comprehensive with agency repair
Sum Insured (vehicle value) : AED {wes(si * 100, False)}

Renewal premium     : AED {wes(net)}
VAT 5%              : AED {wes(vat)}
Total payable       : AED {wes(tot)}

To renew, reply to this email or visit sukoon.com/renew. An RTA passing is not needed if you renew before the expiry date.

Kind regards,
Motor Renewals Team
Sukoon Insurance PJSC (formerly Oman Insurance Company), P.O. Box 5209, Dubai, UAE. Regulated by the Central Bank of the UAE, registration number 9.
{UAE_VAT}
"""
    return case('renewal_due', 'AE', 'Sukoon Insurance <motor.renewals@sukoon.com>',
                f'Motor renewal - {reg} - {pol}', body, '+04:00', ra,
                ['motor', 'vat_total', 'uae'],
                dict(kind='renewal_due', insurer='Sukoon Insurance PJSC',
                     insurer_aliases=['sukoon', 'oman insurance'],
                     policy_kind='motor', renews_on=iso(exp),
                     premium_minor=tot, currency='AED',
                     sum_insured_minor=si * 100, policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_orient_home_via_bank(r):
    rd, ra = recv(r, tz='+04:00')
    exp = rd + days(r.randint(8, 30))
    nm = name(r, True)
    pol = f'HCP-{digits(r, 2)}-{digits(r, 6)}'
    prem = amt(r, 380, 1150)
    si = r.choice([100000, 150000, 200000, 250000])
    body = f"""
Dear {nm},

Renewal of your Home Contents Insurance

As your bank, we would like to remind you that your home insurance arranged through Emirates NBD and underwritten by Orient Insurance PJSC expires on {f_long(exp)}.

Policy number        : {pol}
Insured address      : Apartment {r.randint(101, 2405)}, {r.choice(['Marina Gate 2', 'Al Khail Heights', 'Remraam', 'Sobha Hartland', 'The Greens'])}, Dubai
Contents sum insured : AED {wes(si * 100, False)}
Annual premium (incl. VAT) : AED {wes(prem)}

The renewal premium will be charged to your Emirates NBD credit card ending {digits(r, 4)} on the expiry date unless you tell us otherwise. To opt out, call 600 54 0000.

Emirates NBD Bank PJSC acts as a corporate agent of Orient Insurance PJSC. The insurance is underwritten by Orient Insurance PJSC and is not a bank product.

Yours sincerely,
Bancassurance Team, Emirates NBD
"""
    return case('renewal_due', 'AE',
                'Emirates NBD <bancassurance@emiratesnbd.com>',
                'Your home insurance renewal', body, '+04:00', ra,
                ['home', 'bank_sells_insurer', 'uae'],
                dict(kind='renewal_due', insurer='Orient Insurance PJSC',
                     insurer_aliases=['orient insurance', 'orient'],
                     policy_kind='home', renews_on=iso(exp),
                     premium_minor=prem, currency='AED',
                     sum_insured_minor=si * 100, policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_takaful_emarat_health(r):
    rd, ra = recv(r, tz='+04:00')
    exp = rd + days(r.randint(12, 40))
    nm = name(r, True)
    pol = f'TE/IND/{digits(r, 6)}/{rd.year % 100}'
    contrib = amt(r, 4200, 9800)
    body = f"""
Assalamu alaikum {nm},

Your individual health takaful plan with Takaful Emarat will expire on {f_us(exp)}.

Certificate / policy no : {pol}
Plan                    : Ecare Plus health plan
Network                 : NextCare RN2
Renewal contribution    : AED {wes(contrib)} (VAT inclusive)

Under the Dubai Health Authority rules, every resident must hold valid health cover. Please renew before the expiry date to avoid fines and gaps in cover.

Renew through our website or call 800 TAKAFUL.

Takaful Emarat - Insurance (PSC), licensed by the Central Bank of the UAE.
"""
    return case('renewal_due', 'AE',
                'Takaful Emarat <customercare@takafulemarat.com>',
                'Renewal reminder: your health plan', body, '+04:00', ra,
                ['health', 'takaful', 'uae'],
                dict(kind='renewal_due', insurer='Takaful Emarat - Insurance (PSC)',
                     insurer_aliases=['takaful emarat'], policy_kind='health',
                     renews_on=iso(exp), premium_minor=contrib, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 2)
def ren_coverfox_bike_compare(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(6, 26))
    nm = name(r)
    held = r.choice([('Bajaj General Insurance', ['bajaj general', 'bajaj allianz']),
                     ('Shriram General Insurance', ['shriram general']),
                     ('Royal Sundaram General Insurance', ['royal sundaram'])])
    pol = f'OG-{rd.year % 100 + 1}-{digits(r, 4)}-{digits(r, 4)}-{digits(r, 8)}'
    hp = amt(r, 900, 2400)
    others = [(n, hp + r.randint(-300, 400) * 100 + r.randint(0, 99)) for n in
              r.sample(['Digit', 'Acko', 'Tata AIG', 'HDFC ERGO', 'Zuno', 'IFFCO Tokio'], 3)]
    lines = '\n'.join(f'  {n:<22} Rs. {inr(p)}' for n, p in others)
    bike = r.choice(['Honda Activa 6G', 'Royal Enfield Classic 350', 'TVS Jupiter',
                     'Bajaj Pulsar NS200', 'Yamaha FZ-S'])
    body = f"""
Hi {first(nm)},

Your bike insurance expires on {f_mon_sp(exp)}

Bike: {bike} ({reg_in(r)})
Current insurer: {held[0]}
Policy no: {pol}

Renewal premium with {held[0]}: Rs. {inr(hp)} (incl. GST)

Want to compare? Here is what other insurers are offering for the same bike:
{lines}

Renew in 2 minutes. No inspection, no paperwork.

Team Coverfox
Coverfox Insurance Broking Pvt. Ltd. IRDAI Direct Broker (Life and General) Licence No. 190, valid till 2027. CIN: U66000MH2010PTC201479.
{IRDAI_FOOT}
"""
    return case('renewal_due', 'IN', 'Coverfox <renewals@coverfox.com>',
                f'{first(nm)}, your bike insurance is expiring soon', body,
                '+05:30', ra, ['motor', 'broker', 'other_quotes'],
                dict(kind='renewal_due', insurer=held[0],
                     insurer_aliases=held[1], policy_kind='motor',
                     renews_on=iso(exp), premium_minor=hp, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_renewbuy_health_no_premium(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(20, 50))
    nm = name(r)
    pol = digits(r, 14)
    body = f"""
Dear {nm},

This is a gentle reminder from your RenewBuy advisor {r.choice(['Sunil', 'Rakesh', 'Anupama', 'Farida'])} that your Niva Bupa health insurance policy is coming up for renewal.

Plan          : ReAssure 2.0 Platinum+
Policy No.    : {pol}
Expiry date   : {f_ord(exp)}

Your renewal quote will be shared shortly. Renewing before expiry keeps your waiting periods and cumulative bonus intact.

If you'd like to add a family member or increase your cover, simply reply to this mail.

Regards,
RenewBuy (D2C Insurance Broking Pvt. Ltd.), IRDAI Licence No. 787.
Insurer: Niva Bupa Health Insurance Company Limited.
"""
    return case('renewal_due', 'IN', 'RenewBuy <care@renewbuy.com>',
                'Your health policy renewal is coming up', body, '+05:30', ra,
                ['health', 'broker', 'no_premium'],
                dict(kind='renewal_due',
                     insurer='Niva Bupa Health Insurance Company Limited',
                     insurer_aliases=['niva bupa', 'niva'], policy_kind='health',
                     renews_on=iso(exp), policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_care_sms(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(4, 20))
    pol = digits(r, 8)
    prem = amt(r, 11000, 34000, paise=False)
    body = f"""
Dear Customer, your Care Supreme health insurance policy {pol} expires on {f_mon2(exp)}. Renew now for Rs.{prem // 100} & stay protected: careinsurance.com/rn/{digits(r, 6)} -Care Health Insurance
"""
    return case('renewal_due', 'IN',
                'Care Health Insurance <alerts@careinsurance.com>',
                'Policy expiring soon', body, '+05:30', ra,
                ['health', 'sms_style', 'two_digit_year'],
                dict(kind='renewal_due', insurer='Care Health Insurance Limited',
                     insurer_aliases=['care health', 'care insurance'],
                     policy_kind='health', renews_on=iso(exp),
                     premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_newindia_psu(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(14, 40))
    nm = name(r)
    pol = f'{r.choice(["7612", "3110", "1405"])}{digits(r, 4)}34{digits(r, 8)}'
    si = r.choice([300000, 500000, 800000])
    prem = amt(r, 9000, 24000)
    body = f"""
THE NEW INDIA ASSURANCE CO. LTD.
(Government of India Undertaking)
Divisional Office {r.randint(11, 99)}{r.randint(10, 99)}00, {r.choice(['Chennai', 'Kochi', 'Bengaluru', 'Nagpur'])}

RENEWAL NOTICE

Sh./Smt. {nm}

Sir/Madam,

Re: Renewal of your health insurance - New India Mediclaim Policy No. {pol}

Your above policy expires at midnight on {f_dot(exp)}. You are requested to renew the policy on or before the date of expiry to ensure continuity of benefits.

Sum Insured : Rs. {inr(si * 100, False)}/-
Renewal Premium (inclusive of GST) : Rs. {inr(prem)}

The premium may be paid online at www.newindia.co.in, through our mobile app, or at the office by cheque/DD drawn in favour of The New India Assurance Co. Ltd.

Please note that the renewal premium is subject to change in case of any claim reported in the current policy period.

Yours faithfully,
Divisional Manager
"""
    return case('renewal_due', 'IN',
                'New India Assurance <do{0}@newindia.co.in>'.format(r.randint(110, 990)),
                f'Renewal Notice: Policy No. {pol}', body, '+05:30', ra,
                ['health', 'psu', 'dot_dates', 'renewal_word'],
                dict(kind='renewal_due',
                     insurer='The New India Assurance Co. Ltd.',
                     insurer_aliases=['new india'], policy_kind='health',
                     renews_on=iso(exp), premium_minor=prem, currency='INR',
                     sum_insured_minor=si * 100, policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_tataaig_travel_annual(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(10, 35))
    nm = name(r)
    pol = f'{r.choice(["4800", "4810"])}{digits(r, 6)}'
    prem = amt(r, 6500, 14500)
    body = f"""
Dear {nm},

Your annual multi-trip travel insurance (Tata AIG Travel Guard Plus) ends on {f_usshort(exp)}.

Policy number : {pol}
Plan          : Annual Multi Trip, worldwide excluding USA/Canada, max 45 days per trip
Renewal premium : INR {inr(prem)} including GST

Planning trips in the new year? Renew today and travel without worry. You can also upgrade to worldwide including USA/Canada at the time of renewal.

Tata AIG General Insurance Company Limited, Peninsula Business Park, Tower A, 15th Floor, G.K. Marg, Lower Parel, Mumbai 400013. IRDAI Reg. No. 108. CIN: U85110MH2000PLC128425.
"""
    return case('renewal_due', 'IN', 'Tata AIG <travel@tataaig.com>',
                'Your travel policy is ending soon', body, '+05:30', ra,
                ['travel', 'renewal_word'],
                dict(kind='renewal_due',
                     insurer='Tata AIG General Insurance Company Limited',
                     insurer_aliases=['tata aig'], policy_kind='travel',
                     renews_on=iso(exp), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_gig_health_members(r):
    rd, ra = recv(r, tz='+04:00')
    exp = rd + days(r.randint(15, 40))
    nm = name(r, True)
    pol = f'GIG/HL/{rd.year}/{digits(r, 6)}'
    ps = [amt(r, 3800, 7200), amt(r, 3600, 6800), amt(r, 1800, 3100)]
    net = sum(ps)
    vat = int(round(net * 0.05))
    tot = net + vat
    body = f"""
Dear {nm},

Your GIG Gulf health insurance renewal

Your Smart Health policy {pol} expires on {f_slash(exp)}. Your renewal premium for {rd.year + 1} is shown below.

Member                     Category     Premium (AED)
{nm:<26} Principal    {wes(ps[0])}
Spouse                     Dependent    {wes(ps[1])}
Child                      Dependent    {wes(ps[2])}
-----------------------------------------------------
Sub total                               {wes(net)}
VAT 5%                                  {wes(vat)}
Total renewal premium                   {wes(tot)}

To accept these terms, click Renew in the GIG Gulf app before the expiry date.

Gulf Insurance Group (Gulf) B.S.C. (c) (formerly AXA Gulf), Dubai Branch, licensed by the Central Bank of the UAE.
"""
    return case('renewal_due', 'AE', 'GIG Gulf <renewals@gig-gulf.com>',
                f'Health renewal terms - {pol}', body, '+04:00', ra,
                ['health', 'per_member_total', 'vat_total', 'uae'],
                dict(kind='renewal_due', insurer='Gulf Insurance Group (Gulf)',
                     insurer_aliases=['gig gulf', 'gig', 'gulf insurance group', 'axa gulf'],
                     policy_kind='health', renews_on=iso(exp),
                     premium_minor=tot, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 2)
def ren_lapse_revival(r):
    rd, ra = recv(r)
    due = rd - days(r.randint(70, 200))
    nm = name(r)
    ins = r.choice([('PNB MetLife', 'PNB MetLife India Insurance Company Limited', ['pnb metlife'], 'PNB MetLife Guaranteed Future Plan', 'savings plan'),
                    ('Bajaj Life', 'Bajaj Allianz Life Insurance Co. Ltd.', ['bajaj allianz life', 'bajaj life', 'bajaj allianz'], 'Bajaj Allianz Life Assured Wealth Goal', 'savings plan')])
    pol = digits(r, 8) if ins[0] == 'PNB MetLife' else '0' + digits(r, 8)
    body = f"""
Dear {nm},

Your policy has lapsed - revive it today

We regret to inform you that your {ins[3]} ({ins[4]}) policy number {pol} has lapsed as the premium due on {f_mon(due)} was not received within the grace period.

What this means: the life cover and other benefits under the policy are not available while it is lapsed.

The good news: you can revive your policy within five years from the date of the first unpaid premium by paying the outstanding premiums along with interest. Depending on the time elapsed, a declaration of good health may be required.

To revive, log in to the customer portal or contact your nearest branch.

Regards,
Customer Service
{ins[1]}
"""
    return case('renewal_due', 'IN',
                f'{ins[0]} <service@{ins[0].lower().replace(" ", "")}.co.in>',
                f'Policy {pol} has lapsed: revival options', body, '+05:30', ra,
                ['life', 'lapse_revival'],
                dict(kind='renewal_due', kind_alt='policy_ended',
                     insurer=ins[1], insurer_aliases=ins[2],
                     policy_kind='life_savings', policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_digit_car_idv_si(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(7, 28))
    nm = name(r)
    pol = f'D{digits(r, 9)}'
    idv = r.randint(310, 690) * 500
    base = amt(r, 7000, 15500)
    g = gst(base)
    tot = base + g
    body = f"""
Hey {first(nm)},

Your Digit car insurance is about to expire on {f_long(exp)}.

Policy No: {pol}
Car: {r.choice(CARS_IN)}
IDV / Sum Insured: Rs. {inr(idv * 100, False)}
Plan: Comprehensive with Zero Depreciation

Premium: Rs. {inr(base)} + GST Rs. {inr(g)} = Rs. {inr(tot)}

Renew in a few taps: digit.link/renew

Made simple by Digit.
Go Digit General Insurance Ltd. IRDAI Reg. No. 158. CIN: L66010KA2016PLC103934. Atlantis, 95, 4th B Cross Road, Koramangala Industrial Layout, 5th Block, Bengaluru 560095.
"""
    return case('renewal_due', 'IN', 'Digit Insurance <hello@godigit.com>',
                'Your car insurance expires soon', body, '+05:30', ra,
                ['motor', 'idv_si'],
                dict(kind='renewal_due', insurer='Go Digit General Insurance Ltd.',
                     insurer_aliases=['digit', 'go digit'], policy_kind='motor',
                     renews_on=iso(exp), premium_minor=tot, currency='INR',
                     sum_insured_minor=idv * 100, policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_zurich_kotak_yearless(r):
    rd, ra = recv(r, a=D(2026, 12, 8), b=D(2026, 12, 22))
    exp = D(2027, 1, r.randint(2, 12))
    nm = name(r)
    pol = f'{digits(r, 4)}{r.choice(["MT", "PC"])}{digits(r, 8)}'
    prem = amt(r, 9000, 21000)
    body = f"""
Dear {nm},

Just {(exp - rd).days} days to go! Your car insurance policy {pol} with Zurich Kotak General Insurance expires on {ordn(exp.day)} {MON[exp.month - 1]}.

Renew now at Rs. {inr(prem)} (inclusive of taxes) and keep your NCB.

Renew: zurichkotak.com/renew

Zurich Kotak General Insurance Company (India) Limited (formerly Kotak Mahindra General Insurance Company Limited). IRDAI Reg. No. 152. CIN: U66000MH2014PLC260291.
"""
    return case('renewal_due', 'IN',
                'Zurich Kotak General Insurance <care@zurichkotak.com>',
                'Your car insurance renewal', body, '+05:30', ra,
                ['motor', 'yearless_date'],
                dict(kind='renewal_due',
                     insurer='Zurich Kotak General Insurance Company (India) Limited',
                     insurer_aliases=['zurich kotak', 'kotak'], policy_kind='motor',
                     renews_on=iso(exp), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_pbae_broker_motor(r):
    rd, ra = recv(r, tz='+04:00')
    exp = rd + days(r.randint(9, 30))
    nm = name(r, True)
    held = r.choice([('Al Sagr National Insurance Company', ['al sagr']),
                     ('Fidelity United Insurance', ['fidelity united']),
                     ('Dubai National Insurance', ['dubai national', 'dni'])])
    pol = f'{r.choice(["MOT", "MC", "PMV"])}/{digits(r, 3)}/{digits(r, 6)}'
    prem = amt(r, 1200, 3400)
    body = f"""
Hi {first(nm)},

Your car insurance with {held[0]} expires on {f_long(exp)}.

Policy number: {pol}
Car: {r.choice(CARS_AE)} ({rd.year - r.randint(1, 6)})
Plate: {reg_ae(r)}

Your renewal price with {held[0]}: AED {wes(prem)} incl. VAT

We also compared 20+ insurers for you. Log in to see cheaper options with the same cover.

Policybazaar.ae
Policybazaar Insurance Brokers Private Limited, licensed by the Central Bank of the UAE, broker licence no. 252.
"""
    return case('renewal_due', 'AE',
                'Policybazaar.ae <renewal@policybazaar.ae>',
                'Your car insurance renewal is due', body, '+04:00', ra,
                ['motor', 'broker', 'uae'],
                dict(kind='renewal_due', insurer=held[0],
                     insurer_aliases=held[1], policy_kind='motor',
                     renews_on=iso(exp), premium_minor=prem, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_abhi_gst_table(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(12, 40))
    nm = name(r)
    pol = f'{r.choice(["31", "21"])}-{rd.year % 100}-{digits(r, 7)}-00'
    base = amt(r, 12000, 30000)
    g = gst(base)
    tot = base + g
    body = f"""
Dear {nm},

It's time to renew your Activ One health insurance

Policy number : {pol}
Policy end date : {f_mon_sp(exp)}

| Particulars          | Amount (Rs.) |
|----------------------|--------------|
| Base premium         | {inr(base):>12} |
| GST                  | {inr(g):>12} |
| Renewal premium      | {inr(tot):>12} |

You earned HealthReturns of Rs. {r.randint(800, 4200)} this year, which you can use towards this renewal.

Aditya Birla Health Insurance Co. Limited. IRDAI Reg. 153. CIN: U66000MH2015PLC263677. One World Center, Tower 1, Jupiter Mills Compound, Senapati Bapat Marg, Mumbai 400013.
"""
    return case('renewal_due', 'IN',
                'Aditya Birla Health Insurance <care.healthinsurance@adityabirlacapital.com>',
                'Renew your Activ One policy', body, '+05:30', ra,
                ['health', 'pipe_table', 'gst_total'],
                dict(kind='renewal_due',
                     insurer='Aditya Birla Health Insurance Co. Limited',
                     insurer_aliases=['aditya birla health', 'aditya birla'],
                     policy_kind='health', renews_on=iso(exp),
                     premium_minor=tot, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_axismax_savings(r):
    rd, ra = recv(r)
    due = rd + days(r.randint(6, 30))
    nm = name(r)
    pol = digits(r, 9)
    prem = r.choice([50000, 100000, 60000, 120000, 36000]) * 100
    body = f"""
Dear {nm},

Gentle reminder: your premium is due

Policy number : {pol}
Plan          : Axis Max Life Smart Wealth Plan (non-linked savings plan)
Premium due date : {f_dash(due)}
Premium amount   : Rs. {inr(prem)}
Payment frequency: Annual

Pay on time to continue enjoying guaranteed income benefits.

Axis Max Life Insurance Limited (formerly Max Life Insurance Company Limited). IRDAI Regn. No. 104. CIN: U74899PB2000PLC045626.
"""
    return case('renewal_due', 'IN', 'Axis Max Life <service.helpdesk@axismaxlife.com>',
                'Premium due reminder', body, '+05:30', ra,
                ['life', 'next_due'],
                dict(kind='renewal_due', insurer='Axis Max Life Insurance Limited',
                     insurer_aliases=['axis max life', 'max life'],
                     policy_kind='life_savings', renews_on=iso(due),
                     premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_daman_no_premium(r):
    rd, ra = recv(r, tz='+04:00')
    exp = rd + days(r.randint(20, 45))
    nm = name(r, True)
    card = f'{digits(r, 3)}-{digits(r, 4)}-{digits(r, 7)}-{digits(r, 1)}'
    pol = f'{digits(r, 4)}/{rd.year}/{digits(r, 5)}'
    body = f"""
Dear {nm},

Your Daman Enhanced health insurance policy will expire on {f_slash(exp)}.

Policy number: {pol}
Member card number: {card}

Please contact your employer or your Daman account manager to renew your cover before the expiry date. Health insurance is mandatory in the Emirate of Abu Dhabi.

The National Health Insurance Company - Daman PJSC
"""
    return case('renewal_due', 'AE', 'Daman <noreply@damanhealth.ae>',
                'Your health insurance is expiring', body, '+04:00', ra,
                ['health', 'no_premium', 'uae'],
                dict(kind='renewal_due',
                     insurer='The National Health Insurance Company - Daman PJSC',
                     insurer_aliases=['daman'], policy_kind='health',
                     renews_on=iso(exp), policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_metlife_usd_term(r):
    rd, ra = recv(r, tz='+04:00')
    due = rd + days(r.randint(8, 30))
    nm = name(r, True)
    pol = f'AE{digits(r, 9)}'
    prem = amt(r, 600, 2600)
    body = f"""
Dear {nm},

This is a reminder that the premium for your term life insurance policy is due.

Policy number     : {pol}
Plan              : MetLife Term Life Protector
Premium due date  : {f_us(due)}
Premium amount    : USD {wes(prem)}

If you pay by standing instruction, no action is needed and the amount will be collected on the due date.

MetLife Gulf, a branch of MetLife Services and Solutions LLC (American Life Insurance Company), Dubai, UAE. Registered with the Central Bank of the UAE.
"""
    return case('renewal_due', 'AE', 'MetLife Gulf <customer.care@metlife.ae>',
                'Premium due reminder', body, '+04:00', ra,
                ['life', 'usd', 'term', 'uae'],
                dict(kind='renewal_due', insurer='MetLife',
                     insurer_aliases=['metlife'], policy_kind='life_term',
                     renews_on=iso(due), premium_minor=prem, currency='USD',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_royalsundaram_home(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(14, 40))
    nm = name(r)
    pol = f'HSH{digits(r, 7)}{r.randint(10, 99)}'
    si_b = r.choice([2500000, 4000000, 6000000])
    si_c = r.choice([500000, 800000, 1000000])
    prem = amt(r, 2200, 6400)
    body = f"""
Dear {nm},

Renewal reminder for your home insurance

Policy No.  : {pol}
Product     : Home Shield Insurance
Expiry Date : {f_mon(exp)}

Cover          Sum Insured (Rs.)
Building       {inr(si_b * 100, False)}
Contents       {inr(si_c * 100, False)}

Renewal premium (incl. GST): Rs. {inr(prem)}

Renew at royalsundaram.in or call 1860 258 0000.

Royal Sundaram General Insurance Co. Limited, Vishranthi Melaram Towers, No. 2/319, Rajiv Gandhi Salai (OMR), Karapakkam, Chennai 600097. IRDAI Reg. No. 102.
"""
    return case('renewal_due', 'IN',
                'Royal Sundaram <customer.services@royalsundaram.in>',
                f'Home Shield renewal - {pol}', body, '+05:30', ra,
                ['home', 'two_sums_insured'],
                dict(kind='renewal_due',
                     insurer='Royal Sundaram General Insurance Co. Limited',
                     insurer_aliases=['royal sundaram'], policy_kind='home',
                     renews_on=iso(exp), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_salama_bilingual(r):
    rd, ra = recv(r, tz='+04:00')
    exp = rd + days(r.randint(10, 30))
    nm = name(r, True)
    pol = f'SAL-MT-{digits(r, 7)}'
    prem = amt(r, 950, 2900)
    body = f"""
عزيزي العميل / Dear Valued Customer,

{nm}

تذكير بتجديد وثيقة التكافل للمركبات
Motor takaful renewal reminder

Policy No. / رقم الوثيقة: {pol}
Expiry date / تاريخ الانتهاء: {f_slash(exp)}
Renewal contribution / مساهمة التجديد: AED {wes(prem)} (inclusive of VAT)

Renew online at salama.ae or visit any of our branches.

Islamic Arab Insurance Company (Salama) PJSC
"""
    return case('renewal_due', 'AE', 'Salama <motor@salama.ae>',
                'Motor takaful renewal reminder / تذكير بالتجديد', body,
                '+04:00', ra, ['motor', 'takaful', 'bilingual', 'uae'],
                dict(kind='renewal_due',
                     insurer='Islamic Arab Insurance Company (Salama) PJSC',
                     insurer_aliases=['salama'], policy_kind='motor',
                     renews_on=iso(exp), premium_minor=prem, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('renewal_due', 1)
def ren_iffco_health_si_slash(r):
    rd, ra = recv(r)
    exp = rd + days(r.randint(10, 35))
    nm = name(r)
    pol = f'{digits(r, 8)}'
    si = r.choice([300000, 500000, 1000000])
    prem = amt(r, 8000, 19000)
    body = f"""
Dear Sir/Madam,

Greetings from IFFCO-TOKIO!

Kind attention: {nm}

Your Individual Medishield health insurance policy no. {pol} is due for renewal on {f_dash(exp)}.

Sum Insured: Rs. {inr(si * 100, False)}/-
Renewal Premium: Rs. {inr(prem)} (incl. GST)

Please renew before the due date to enjoy continuity benefits. For online renewal visit www.iffcotokio.co.in.

IFFCO-TOKIO General Insurance Co. Ltd. IRDAI Reg. No. 106. CIN: U74899DL2000PLC107621.
"""
    return case('renewal_due', 'IN', 'IFFCO Tokio <renewals@iffcotokio.co.in>',
                'Renewal due: Individual Medishield policy', body, '+05:30', ra,
                ['health'],
                dict(kind='renewal_due',
                     insurer='IFFCO-TOKIO General Insurance Co. Ltd.',
                     insurer_aliases=['iffco tokio', 'iffco-tokio', 'iffco'],
                     policy_kind='health', renews_on=iso(exp),
                     premium_minor=prem, currency='INR',
                     sum_insured_minor=si * 100, policy_last4=last4(pol)))


# ------------------------------------------------------------- premium_paid

@ins_pos('premium_paid', 2)
def paid_lic_receipt(r):
    rd, ra = recv(r)
    paid = rd - days(r.randint(0, 2))
    nm = name(r)
    pol = digits(r, 9)
    inst = amt(r, 5000, 30000, paise=False)
    first_year = r.random() < 0.3
    tax = int(round(inst * (0.045 if first_year else 0.0225)))
    tot = inst + tax
    mode = r.choice([('YLY', 12), ('HLY', 6), ('QLY', 3)])
    nxt = add_months(paid, mode[1])
    plan = r.choice(['915 / Jeevan Anand', '914 / New Endowment Plan', '736 / Jeevan Labh', '717 / Single Premium Endowment'])
    body = f"""
Life Insurance Corporation of India
Renewal Premium Receipt (e-Receipt)

Receipt No.       : {digits(r, 12)}
Date of receipt   : {f_slash(paid)}
Policy No.        : {pol}
Name              : {nm.upper()}
Plan / Term       : {plan} / {r.choice([16, 20, 21, 25])}
Mode              : {mode[0]}
(Amounts in Rs.)
Instalment Premium: {inr(inst)}
Late Fee          : 0.00
GST               : {inr(tax)}
Total Amount      : {inr(tot)}
Next Due          : {f_slash(nxt).replace('/', '/')}
Mode of payment   : Net Banking

This is a computer generated receipt and does not require signature. For tax purposes, please retain this receipt.
"""
    return case('premium_paid', 'IN', 'LIC of India <ereceipt@licindia.com>',
                f'Premium Receipt for Policy No. {pol}', body, '+05:30', ra,
                ['life', 'lic', 'next_due', 'gst_total'],
                dict(kind='premium_paid',
                     insurer='Life Insurance Corporation of India',
                     insurer_aliases=['lic', 'life insurance corporation'],
                     paid_on=iso(paid), premium_minor=tot, currency='INR',
                     renews_on=iso(nxt), policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_hdfcergo_renewal_will_send(r):
    rd, ra = recv(r)
    paid = rd
    nm = name(r)
    pol = f'2856 {digits(r, 4)} {digits(r, 4)} {digits(r, 4)} 000'
    prem = amt(r, 14000, 38000)
    body = f"""
Dear {nm},

Thank you for renewing with HDFC ERGO!

We have received your payment of Rs. {inr(prem)} on {f_mon_sp(paid)} towards renewal of your health insurance policy (my:Optima Secure).

Policy number   : {pol}
Transaction ID  : {r.choice(['PAYU', 'RZP', 'BD'])}{digits(r, 10)}
Payment mode    : UPI

Your renewed policy document will be sent to this email ID within 2 working days.

Warm regards,
HDFC ERGO General Insurance Company Limited. IRDAI Reg. No. 146. CIN: U66030MH2007PLC177117. Registered & Corporate Office: 1st Floor, HDFC House, 165-166 Backbay Reclamation, H. T. Parekh Marg, Churchgate, Mumbai 400020.
"""
    return case('premium_paid', 'IN', 'HDFC ERGO <noreply@hdfcergo.com>',
                'Payment received - thank you', body, '+05:30', ra,
                ['health', 'will_send', 'renewal_word'],
                dict(kind='premium_paid',
                     insurer='HDFC ERGO General Insurance Company Limited',
                     insurer_aliases=['hdfc ergo'], policy_kind='health',
                     paid_on=iso(paid), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_bajaj_issued_attached(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'OG-{rd.year % 100 + 1}-{digits(r, 4)}-1801-{digits(r, 8)}'
    prem = amt(r, 5200, 16800)
    body = f"""
Dear {nm},

Payment Successful

Amount paid : Rs. {inr(prem)}
Paid on     : {f_slash(rd)}
Policy no.  : {pol}
Product     : Private Car Package Policy (car insurance)

Your policy has been issued and the policy copy is attached to this email. You can also download it from the Caringly Yours app.

Bajaj General Insurance Limited (formerly Bajaj Allianz General Insurance Company Limited). IRDAI Reg. No. 113. CIN: U66010PN2000PLC015329. Bajaj Allianz House, Airport Road, Yerawada, Pune 411006.
"""
    return case('premium_paid', 'IN', 'Bajaj General Insurance <bagichelp@bajajgeneral.in>',
                f'Payment confirmation - {pol}', body, '+05:30', ra,
                ['motor', 'issued_attached'],
                dict(kind='premium_paid', kind_alt='policy_issued',
                     insurer='Bajaj General Insurance Limited',
                     insurer_aliases=['bajaj general', 'bajaj allianz', 'bajaj'],
                     policy_kind='motor', paid_on=iso(rd), premium_minor=prem,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_orient_card_uae(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'MOT-{digits(r, 2)}-{rd.year}-{digits(r, 6)}'
    prem = amt(r, 1100, 4300)
    body = f"""
Dear {nm},

Payment receipt

We confirm receipt of your payment for the renewal of your motor insurance policy.

Receipt number : RCPT{digits(r, 8)}
Date           : {f_long(rd)}
Policy number  : {pol}
Amount received: AED {wes(prem)}
Paid by        : Visa card ending {digits(r, 4)}

Your renewed policy schedule and certificate will be emailed separately once processed.

Orient Insurance PJSC, a member of Al-Futtaim Group. P.O. Box 27966, Dubai, UAE.
"""
    return case('premium_paid', 'AE', 'Orient Insurance <receipts@orientinsurance.ae>',
                f'Payment receipt - {pol}', body, '+04:00', ra,
                ['motor', 'uae'],
                dict(kind='premium_paid', insurer='Orient Insurance PJSC',
                     insurer_aliases=['orient insurance', 'orient'],
                     policy_kind='motor', paid_on=iso(rd), premium_minor=prem,
                     currency='AED', policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_tataaia_nach_next(r):
    rd, ra = recv(r)
    paid = rd - days(r.randint(0, 3))
    nm = name(r)
    pol = f'U{digits(r, 9)}'
    prem = amt(r, 18000, 110000, paise=False)
    nxt = add_months(paid, 12)
    body = f"""
Dear {nm},

Premium received - thank you!

We have successfully collected the renewal premium for your term insurance plan, Tata AIA Sampoorna Raksha Promise, through your NACH mandate.

Policy number       : {pol}
Premium received    : Rs. {inr(prem)}
Date of receipt     : {f_mon(paid)}
Next premium due on : {f_mon(nxt)}

A premium paid certificate for income tax purposes is available on our website.

Tata AIA Life Insurance Company Limited. IRDAI Regn. No. 110. CIN: U66010MH2000PLC128403.
"""
    return case('premium_paid', 'IN', 'Tata AIA Life <customercare@tataaia.com>',
                'Your premium has been received', body, '+05:30', ra,
                ['life', 'term', 'next_due', 'nach'],
                dict(kind='premium_paid',
                     insurer='Tata AIA Life Insurance Company Limited',
                     insurer_aliases=['tata aia'], policy_kind='life_term',
                     paid_on=iso(paid), premium_minor=prem, currency='INR',
                     renews_on=iso(nxt), policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_sbilife_savings(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'1{r.choice(["J", "M", "P"])}{digits(r, 8)}'
    prem = amt(r, 25000, 100000, paise=False, step=500)
    nxt = add_months(rd, 12)
    body = f"""
Dear {nm},

Thank you for paying your renewal premium.

Policy Number : {pol}
Plan Name     : SBI Life - Smart Platina Plus (individual savings plan)
Amount        : Rs. {inr(prem)}
Paid on       : {f_dot(rd)}
Next Due Date : {f_dot(nxt)}

Regards,
SBI Life Insurance Company Limited. IRDAI Regn. No. 111. CIN: L99999MH2000PLC129113. Natraj, M.V. Road & Western Express Highway Junction, Andheri (East), Mumbai 400069.
"""
    return case('premium_paid', 'IN', 'SBI Life <info@sbilife.co.in>',
                'Renewal premium acknowledgement', body, '+05:30', ra,
                ['life', 'next_due', 'dot_dates'],
                dict(kind='premium_paid',
                     insurer='SBI Life Insurance Company Limited',
                     insurer_aliases=['sbi life'], policy_kind='life_savings',
                     paid_on=iso(rd), premium_minor=prem, currency='INR',
                     renews_on=iso(nxt), policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_emirates_ins_home(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'EIC/HH/{digits(r, 6)}'
    prem = amt(r, 420, 1600)
    body = f"""
Dear {nm},

Thank you for choosing Emirates Insurance.

This confirms that we received AED {wes(prem)} on {f_slash(rd)} for your Home Insurance policy {pol}.

Payment reference: EI{digits(r, 9)}

Emirates Insurance Company PSC, P.O. Box 3856, Abu Dhabi, UAE.
"""
    return case('premium_paid', 'AE', 'Emirates Insurance <info@eminsco.com>',
                'Payment confirmation', body, '+04:00', ra,
                ['home', 'uae', 'short'],
                dict(kind='premium_paid', insurer='Emirates Insurance Company PSC',
                     insurer_aliases=['emirates insurance'], policy_kind='home',
                     paid_on=iso(rd), premium_minor=prem, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_pb_niva_receipt(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 14)
    prem = amt(r, 16000, 46000, paise=False)
    body = f"""
Hi {first(nm)},

Your payment was successful!

Insurer      : Niva Bupa Health Insurance
Plan         : ReAssure 2.0 (health insurance)
Policy no.   : {pol}
Amount paid  : Rs. {inr(prem, False)}
Payment date : {f_usshort(rd)}
Booking ID   : PB{digits(r, 9)}

Your renewed policy will be shared by the insurer on your registered email within 24 to 48 hours.

Policybazaar Insurance Brokers Private Limited. IRDAI Direct Broker Code: IRDA/DB 742/19, valid till 09/06/2027. CIN: U74999HR2014PTC053454.
"""
    return case('premium_paid', 'IN', 'Policybazaar <payments@policybazaar.com>',
                'Payment successful for your Niva Bupa policy', body, '+05:30',
                ra, ['health', 'broker', 'will_send'],
                dict(kind='premium_paid',
                     insurer='Niva Bupa Health Insurance Company Limited',
                     insurer_aliases=['niva bupa', 'niva'], policy_kind='health',
                     paid_on=iso(rd), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_dubai_ins_instalment(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'DIC/MED/{rd.year}/{digits(r, 5)}'
    inst = amt(r, 900, 2600)
    q = r.choice([2, 3])
    body = f"""
Dear {nm},

We acknowledge receipt of instalment {q} of 4 for your medical insurance policy.

Policy number      : {pol}
Instalment amount  : AED {wes(inst)}
Received on        : {f_mon_sp(rd)}
Outstanding        : {4 - q} instalment(s)

Thank you,
Dubai Insurance Company (P.S.C.)
"""
    return case('premium_paid', 'AE', 'Dubai Insurance <medical@dubins.ae>',
                f'Instalment received - {pol}', body, '+04:00', ra,
                ['health', 'instalment', 'uae'],
                dict(kind='premium_paid', insurer='Dubai Insurance Company (P.S.C.)',
                     insurer_aliases=['dubai insurance'], policy_kind='health',
                     paid_on=iso(rd), premium_minor=inst, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_icicipru_sms(r):
    rd, ra = recv(r)
    pol = digits(r, 8)
    prem = amt(r, 12000, 60000, paise=False, step=100)
    body = f"""
Dear Customer, Rs.{prem // 100}.00 recd on {f_dash(rd)} for ICICI Pru Life policy {pol} vide txn {digits(r, 10)}. Thank you. Receipt: iprulife.co/r/{digits(r, 6)} -ICICI Prudential Life
"""
    return case('premium_paid', 'IN', 'ICICI Prudential Life <alerts@iciciprulife.com>',
                'Premium received', body, '+05:30', ra,
                ['life', 'sms_style'],
                dict(kind='premium_paid',
                     insurer='ICICI Prudential Life Insurance Company Limited',
                     insurer_aliases=['icici pru', 'icici prudential'],
                     paid_on=iso(rd), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_nri_two_currency(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 8)
    prem = amt(r, 30000, 90000)
    aed_m = int(round(prem / 23.4))
    body = f"""
Dear {nm},

Premium payment confirmation

Thank you for paying the premium for your HDFC Life Sanchay Plus (guaranteed savings plan) from overseas.

Policy number    : {pol}
Premium          : Rs. {inr(prem)}
Amount charged   : AED {wes(aed_m)} on your card ending {digits(r, 4)} (conversion by your card issuer)
Date             : {f_long(rd)}

Note for NRI customers: GST is exempt on premiums paid from an NRE account or in foreign currency, subject to conditions.

HDFC Life Insurance Company Limited. IRDAI Registration No. 101. CIN: L65110MH2000PLC128245.
"""
    return case('premium_paid', 'IN', 'HDFC Life <nri.service@hdfclife.com>',
                'Premium paid successfully', body, '+05:30', ra,
                ['life', 'two_currencies', 'nri'],
                dict(kind='premium_paid',
                     insurer='HDFC Life Insurance Company Limited',
                     insurer_aliases=['hdfc life'], policy_kind='life_savings',
                     paid_on=iso(rd), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_adnt_contribution(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'P{digits(r, 3)}-MTR-{digits(r, 6)}'
    c = amt(r, 850, 2800)
    body = f"""
Dear {nm},

Thank you. Your takaful contribution has been received.

Policy no.       : {pol}
Takaful product  : Motor Takaful Comprehensive
Contribution     : AED {wes(c)}
Received on      : {f_slash(rd)}

Abu Dhabi National Takaful Co. PSC, regulated by the Central Bank of the UAE. All takaful operations are approved by our Internal Sharia Supervision Committee.
"""
    return case('premium_paid', 'AE', 'Abu Dhabi National Takaful <care@takaful.ae>',
                'Contribution received', body, '+04:00', ra,
                ['motor', 'takaful', 'uae'],
                dict(kind='premium_paid', insurer='Abu Dhabi National Takaful Co. PSC',
                     insurer_aliases=['abu dhabi national takaful', 'adnt'],
                     policy_kind='motor', paid_on=iso(rd), premium_minor=c,
                     currency='AED', policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_kotaklife_table(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 8)
    base = amt(r, 20000, 70000, paise=False)
    g = int(round(base * 0.0225))
    tot = base + g
    body = f"""
Dear {nm},

Renewal premium acknowledgement

Policy number : {pol}
Plan          : Kotak Guaranteed Fortune Builder

Premium       : Rs. {inr(base)}
GST           : Rs. {inr(g)}
Total received: Rs. {inr(tot)}
Received on   : {f_mon(rd)}

Kotak Mahindra Life Insurance Company Ltd. IRDAI Regn. No. 107. CIN: U66030MH2000PLC128503.
"""
    return case('premium_paid', 'IN', 'Kotak Life <clientservicedesk@kotak.com>',
                'Renewal premium acknowledgement', body, '+05:30', ra,
                ['life', 'gst_total'],
                dict(kind='premium_paid',
                     insurer='Kotak Mahindra Life Insurance Company Ltd.',
                     insurer_aliases=['kotak life', 'kotak mahindra life', 'kotak'],
                     paid_on=iso(rd), premium_minor=tot, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_acko_renewed(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'DCCR{digits(r, 8)}{r.choice(["01", "02"])}'
    prem = amt(r, 4200, 12800)
    body = f"""
Hi {first(nm)},

Your car insurance is renewed!

We received Rs. {inr(prem)} on {f_usshort(rd)}. Your new policy is attached and is also available in the ACKO app.

Policy number: {pol}

ACKO General Insurance Limited. IRDAI Reg. No. 157. CIN: U66000MH2016PLC287385. #36/5, Hustlehub One East, Somasandrapalya, 27th Main Road, Sector 2, HSR Layout, Bengaluru 560102.
"""
    return case('premium_paid', 'IN', 'ACKO <hello@acko.com>',
                'Car insurance renewed', body, '+05:30', ra,
                ['motor', 'issued_attached'],
                dict(kind='premium_paid', kind_alt='policy_issued',
                     insurer='ACKO General Insurance Limited',
                     insurer_aliases=['acko'], policy_kind='motor',
                     paid_on=iso(rd), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_star_quarterly(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'P/{r.choice(["111200", "161100"])}/01/{rd.year + (1 if rd.month > 6 else 0)}/{digits(r, 6)}'
    q = amt(r, 3500, 9500)
    body = f"""
Dear {nm},

We have received your quarterly instalment premium of Rs. {inr(q)} on {f_slash(rd)} for your health insurance policy {pol} (Star Comprehensive Insurance Policy).

Thank you for staying with Star Health.

Star Health and Allied Insurance Co. Ltd.
"""
    return case('premium_paid', 'IN', 'Star Health <noreply@starhealth.in>',
                'Instalment premium received', body, '+05:30', ra,
                ['health', 'instalment'],
                dict(kind='premium_paid',
                     insurer='Star Health and Allied Insurance Co. Ltd.',
                     insurer_aliases=['star health'], policy_kind='health',
                     paid_on=iso(rd), premium_minor=q, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_national_psu(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 6)}{rd.year % 100}{digits(r, 2)}{digits(r, 8)}'
    prem = amt(r, 6000, 22000)
    body = f"""
NATIONAL INSURANCE COMPANY LIMITED
Premium Receipt

Received with thanks from {nm} a sum of Rs. {inr(prem)} through online payment on {f_dash(rd)} towards premium for National Parivar Mediclaim Plus health insurance Policy No. {pol}.

Receipt No: {digits(r, 14)}

This receipt is valid subject to realisation of payment.
Regd. Office: Premises No. 18-0374, Plot No. CBD-81, New Town, Kolkata 700156. IRDAI Reg. No. 58.
"""
    return case('premium_paid', 'IN', 'National Insurance <ereceipt@nic.co.in>',
                'Premium receipt', body, '+05:30', ra,
                ['health', 'psu'],
                dict(kind='premium_paid',
                     insurer='National Insurance Company Limited',
                     insurer_aliases=['national insurance'], policy_kind='health',
                     paid_on=iso(rd), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_souqalmal_travel_will_email(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    ref = f'SQM{digits(r, 7)}'
    prem = amt(r, 95, 640)
    ins = r.choice([('Tokio Marine & Nichido Fire Insurance', ['tokio marine']),
                    ('Watania International Holding', ['watania']),
                    ('Qatar Insurance Company', ['qatar insurance', 'qic'])])
    body = f"""
Hi {first(nm)},

Payment confirmed for your travel insurance

Booking reference: {ref}
Insurer: {ins[0]}
Cover: Single trip, Schengen, 14 days
Amount paid: AED {wes(prem)} (incl. VAT)
Paid on: {f_long(rd)}

Your policy certificate will be emailed to you by the insurer shortly.

Souqalmal.com - licensed insurance broker, Central Bank of the UAE.
"""
    return case('premium_paid', 'AE', 'Souqalmal <insurance@souqalmal.com>',
                'Payment confirmed - travel insurance', body, '+04:00', ra,
                ['travel', 'broker', 'uae', 'no_policy_number'],
                dict(kind='premium_paid', insurer=ins[0],
                     insurer_aliases=ins[1], policy_kind='travel',
                     paid_on=iso(rd), premium_minor=prem, currency='AED'))


@ins_pos('premium_paid', 1)
def paid_edelweiss_life(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 9)}'
    prem = amt(r, 15000, 60000, paise=False)
    body = f"""
Dear {nm},

Thank you for your premium payment of Rs. {inr(prem, False)}/- received on {f_ordlong(rd)} for policy {pol}.

Edelweiss Life Insurance Company Limited (formerly Edelweiss Tokio Life Insurance Company Limited). IRDAI Reg. No. 147.
"""
    return case('premium_paid', 'IN', 'Edelweiss Life <care@edelweisslife.in>',
                'Payment acknowledgement', body, '+05:30', ra,
                ['life', 'short'],
                dict(kind='premium_paid',
                     insurer='Edelweiss Life Insurance Company Limited',
                     insurer_aliases=['edelweiss life', 'edelweiss'],
                     paid_on=iso(rd), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_allianzcare_usd(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'{digits(r, 7)}'
    prem = amt(r, 700, 2400)
    body = f"""
Dear {nm},

We have received your premium payment.

Policy number: {pol}
Plan: International Health Plan, Prestige
Payment received: USD {wes(prem)}
Payment date: {f_mon_sp(rd)}
Next collection: as per your quarterly schedule

Allianz Care is a registered business name of AWP Health & Life DAC.
"""
    return case('premium_paid', 'AE', 'Allianz Care <billing@allianzcare.com>',
                'Payment received', body, '+04:00', ra,
                ['health', 'usd', 'international'],
                dict(kind='premium_paid', insurer='Allianz Care',
                     insurer_aliases=['allianz care', 'allianz'],
                     policy_kind='health', paid_on=iso(rd),
                     premium_minor=prem, currency='USD',
                     policy_last4=last4(pol)))


@ins_pos('premium_paid', 1)
def paid_shriram_two_wheeler(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 5)}/31/{rd.year % 100 + 1}/{digits(r, 6)}'
    prem = amt(r, 700, 2600)
    body = f"""
Dear {nm},

Greetings from Shriram General Insurance.

Premium of Rs. {inr(prem)} for your two wheeler insurance policy no. {pol} has been received on {f_slash(rd)}. Policy copy will be dispatched to your email.

Shriram General Insurance Company Limited. IRDAI Reg. No. 137. E-8, EPIP, RIICO Industrial Area, Sitapura, Jaipur 302022.
"""
    return case('premium_paid', 'IN', 'Shriram General Insurance <mail@shriramgi.com>',
                'Premium received', body, '+05:30', ra,
                ['motor', 'two_wheeler'],
                dict(kind='premium_paid',
                     insurer='Shriram General Insurance Company Limited',
                     insurer_aliases=['shriram general', 'shriram'],
                     policy_kind='motor', paid_on=iso(rd), premium_minor=prem,
                     currency='INR', policy_last4=last4(pol)))


# ------------------------------------------------------------ policy_issued

@ins_pos('policy_issued', 1)
def iss_hdfcergo_motor_schedule(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(0, 3))
    en = add_months(st, 12) - days(1)
    nm = name(r)
    pol = f'2311 {digits(r, 4)} {digits(r, 4)} {digits(r, 4)} 000'
    base = amt(r, 9000, 22000)
    g = gst(base)
    tot = base + g
    idv = r.randint(400, 950) * 1000
    body = f"""
Dear {nm},

Welcome to HDFC ERGO. Your car insurance policy has been issued and the policy schedule is attached (Policy_Schedule_{pol.replace(' ', '')}.pdf).

POLICY SCHEDULE - PRIVATE CAR PACKAGE POLICY
Policy No.            : {pol}
Period of Insurance   : From 00:00 Hrs of {f_slash(st)} To Midnight of {f_slash(en)}
Registration No.      : {reg_in(r)}
Make / Model          : {r.choice(CARS_IN)}
Total IDV             : Rs. {inr(idv * 100, False)}

Premium Details
Net Premium           : Rs. {inr(base)}
IGST @ 18%            : Rs. {inr(g)}
Total Premium         : Rs. {inr(tot)}

Please check the details and inform us within 15 days in case of any discrepancy.

HDFC ERGO General Insurance Company Limited. IRDAI Reg. No. 146. CIN: U66030MH2007PLC177117.
"""
    return case('policy_issued', 'IN', 'HDFC ERGO <policy@hdfcergo.com>',
                f'Your HDFC ERGO Policy No. {pol} is issued', body, '+05:30', ra,
                ['motor', 'period', 'gst_total', 'attachment_name'],
                dict(kind='policy_issued',
                     insurer='HDFC ERGO General Insurance Company Limited',
                     insurer_aliases=['hdfc ergo'], policy_kind='motor',
                     start_on=iso(st), premium_minor=tot, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 2)
def iss_niva_welcome(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(0, 2))
    en = add_months(st, 12) - days(1)
    nm = name(r)
    pol = digits(r, 14)
    si = r.choice([(1000000, '10,00,000'), (2500000, '25,00,000'), (500000, '5,00,000'), (10000000, '1,00,00,000')])
    prem = amt(r, 14000, 52000)
    body = f"""
Dear {nm},

Welcome to the Niva Bupa family!

Thank you for choosing us for your health insurance. Your policy is now active and your welcome kit is attached.

Policy number     : {pol}
Plan              : Aspire Platinum
Policy period     : {f_mon(st)} to {f_mon(en)}
Sum insured       : Rs. {si[1]}
Premium paid      : Rs. {inr(prem)} (inclusive of GST)

Your health ID cards are available in the Niva Bupa Health app.

Niva Bupa Health Insurance Company Limited (formerly Max Bupa Health Insurance Company Limited). IRDAI Reg. No. 145. CIN: L66000DL2008PLC182918.
"""
    return case('policy_issued', 'IN', 'Niva Bupa <welcome@nivabupa.com>',
                'Welcome to Niva Bupa - your policy is active', body, '+05:30',
                ra, ['health', 'period', 'new'],
                dict(kind='policy_issued',
                     insurer='Niva Bupa Health Insurance Company Limited',
                     insurer_aliases=['niva bupa', 'niva'], policy_kind='health',
                     start_on=iso(st), premium_minor=prem, currency='INR',
                     sum_insured_minor=si[0] * 100, policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_care_renewed_new_number(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(0, 5))
    en = add_months(st, 12) - days(1)
    nm = name(r)
    old = digits(r, 8)
    new = digits(r, 8)
    prem = amt(r, 12000, 36000)
    body = f"""
Dear {nm},

Your health insurance policy has been renewed successfully. Please find the renewed policy schedule attached.

Previous policy number : {old}
Renewed policy number  : {new}
Product                : Care Supreme
Policy period          : {f_slash(st)} to {f_slash(en)}
Premium received       : Rs. {inr(prem)}

Care Health Insurance Limited (formerly Religare Health Insurance Company Limited). IRDAI Reg. No. 148. CIN: U66000DL2007PLC161503.
"""
    return case('policy_issued', 'IN', 'Care Health Insurance <renewals@careinsurance.com>',
                'Policy renewed successfully', body, '+05:30', ra,
                ['health', 'renewed_schedule', 'old_new_numbers'],
                dict(kind='policy_issued', kind_alt='premium_paid',
                     insurer='Care Health Insurance Limited',
                     insurer_aliases=['care health', 'care insurance'],
                     policy_kind='health', start_on=iso(st),
                     premium_minor=prem, currency='INR',
                     policy_last4=last4(new)))


@ins_pos('policy_issued', 1)
def iss_adnic_motor_cert(r):
    rd, ra = recv(r, tz='+04:00')
    st = rd + days(r.randint(0, 2))
    en = add_months(st, 12) - days(1)
    nm = name(r, True)
    pol = f'{rd.year}/MV/{digits(r, 2)}/{digits(r, 6)}'
    net = amt(r, 1300, 4800)
    vat = int(round(net * .05))
    tot = net + vat
    si = r.randint(45, 210) * 1000
    body = f"""
Dear {nm},

Thank you for insuring with ADNIC. Your motor policy schedule and certificate are attached.

Policy number        : {pol}
Insured              : {nm}
Vehicle              : {r.choice(CARS_AE)}, Chassis {digits(r, 6)}
Period of insurance  : {f_slash(st)} - {f_slash(en)}
Sum insured          : AED {wes(si * 100)}
Premium              : AED {wes(net)}
VAT                  : AED {wes(vat)}
Total                : AED {wes(tot)}

Abu Dhabi National Insurance Company PJSC (ADNIC), P.O. Box 839, Abu Dhabi, UAE.
"""
    return case('policy_issued', 'AE', 'ADNIC <motor@adnic.ae>',
                f'Motor Policy {pol} - Schedule', body, '+04:00', ra,
                ['motor', 'period', 'vat_total', 'uae'],
                dict(kind='policy_issued',
                     insurer='Abu Dhabi National Insurance Company PJSC',
                     insurer_aliases=['adnic', 'abu dhabi national insurance'],
                     policy_kind='motor', start_on=iso(st), premium_minor=tot,
                     currency='AED', sum_insured_minor=si * 100,
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_lic_new_policy(r):
    rd, ra = recv(r)
    doc = rd - days(r.randint(3, 15))
    nm = name(r)
    pol = digits(r, 9)
    sa = r.choice([500000, 1000000, 1500000, 2000000])
    prem = amt(r, 20000, 80000, paise=False)
    g = int(round(prem * 0.045))
    tot = prem + g
    nxt = add_months(doc, 12)
    body = f"""
Dear {nm},

Welcome to LIC. Your policy has been issued.

Policy No.               : {pol}
Plan                     : LIC's Bima Jyoti (savings plan) - Plan 860
Date of Commencement     : {f_slash(doc)}
Basic Sum Assured        : Rs. {inr(sa * 100, False)}
First Premium (with GST) : Rs. {inr(tot)}
Mode                     : Yearly
Next Premium Due         : {f_slash(nxt)}

The policy bond will be delivered to your registered address. An e-copy is available on the LIC Customer Portal.

Life Insurance Corporation of India
"""
    return case('policy_issued', 'IN', 'LIC of India <newbusiness@licindia.com>',
                f'Policy {pol} issued', body, '+05:30', ra,
                ['life', 'lic', 'sum_assured', 'next_due'],
                dict(kind='policy_issued',
                     insurer='Life Insurance Corporation of India',
                     insurer_aliases=['lic', 'life insurance corporation'],
                     policy_kind='life_savings', start_on=iso(doc),
                     renews_on=iso(nxt), premium_minor=tot, currency='INR',
                     sum_insured_minor=sa * 100, policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_icicipru_term_crore(r):
    rd, ra = recv(r)
    rcd = rd - days(r.randint(1, 6))
    nm = name(r)
    pol = f'{r.choice(["7", "5"])}{digits(r, 7)}'
    sa = r.choice([(10000000, 'Rs. 1 Crore'), (15000000, 'Rs. 1.5 Crore'), (20000000, 'Rs. 2 Crore')])
    prem = amt(r, 12000, 38000)
    body = f"""
Dear {nm},

Congratulations! Your ICICI Pru iProtect Smart term insurance policy is now issued.

Policy number            : {pol}
Risk commencement date   : {f_long(rcd)}
Life cover (sum assured) : {sa[1]}
Annual premium           : Rs. {inr(prem)} (incl. GST)
Policy term              : {r.choice([30, 35, 40])} years

Your policy document is attached. You have a free look period of 30 days to review the terms.

ICICI Prudential Life Insurance Company Limited. IRDAI Regn. No. 105. CIN: L66010MH2000PLC127837.
"""
    return case('policy_issued', 'IN', 'ICICI Prudential Life <welcome@iciciprulife.com>',
                'Your term insurance policy is issued', body, '+05:30', ra,
                ['life', 'term', 'si_words', 'sum_assured'],
                dict(kind='policy_issued',
                     insurer='ICICI Prudential Life Insurance Company Limited',
                     insurer_aliases=['icici pru', 'icici prudential'],
                     policy_kind='life_term', start_on=iso(rcd),
                     premium_minor=prem, currency='INR',
                     sum_insured_minor=sa[0] * 100, policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_tataaig_travel_usd_cover(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(10, 40))
    en = st + days(r.randint(6, 20))
    nm = name(r)
    pol = f'{r.choice(["4800", "4810"])}{digits(r, 6)}'
    prem = amt(r, 1800, 7400)
    body = f"""
Dear {nm},

Your travel insurance policy has been issued. Have a safe trip!

Policy number       : {pol}
Plan                : Travel Guard Plus - Gold
Travel dates        : {f_mon(st)} to {f_mon(en)}
Destination         : {r.choice(['Schengen countries', 'Japan', 'United Kingdom', 'Singapore and Malaysia'])}
Medical expenses cover : USD 1,00,000
Premium paid        : Rs. {inr(prem)} (incl. GST)

Emergency assistance (24x7): +91 22 6820 4444

Tata AIG General Insurance Company Limited. IRDAI Reg. No. 108.
"""
    return case('policy_issued', 'IN', 'Tata AIG <travel@tataaig.com>',
                'Travel policy issued', body, '+05:30', ra,
                ['travel', 'period', 'cover_other_currency'],
                dict(kind='policy_issued',
                     insurer='Tata AIG General Insurance Company Limited',
                     insurer_aliases=['tata aig'], policy_kind='travel',
                     start_on=iso(st), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_gig_travel_eur_cover(r):
    rd, ra = recv(r, tz='+04:00')
    st = rd + days(r.randint(7, 30))
    en = st + days(r.randint(7, 21))
    nm = name(r, True)
    pol = f'TRV/{digits(r, 3)}/{rd.year}/{digits(r, 6)}'
    prem = amt(r, 85, 420)
    body = f"""
Dear {nm},

Your travel insurance certificate is attached. Please carry it for your visa appointment.

Certificate no.     : {pol}
Period              : {f_slash(st)} to {f_slash(en)}
Region              : Schengen
Emergency medical   : EUR 30,000 (meets Schengen visa requirement)
Premium             : AED {wes(prem)} inclusive of VAT

Gulf Insurance Group (Gulf) B.S.C. (c), Dubai Branch.
"""
    return case('policy_issued', 'AE', 'GIG Gulf <travel@gig-gulf.com>',
                'Your travel insurance certificate', body, '+04:00', ra,
                ['travel', 'period', 'cover_other_currency', 'uae'],
                dict(kind='policy_issued', insurer='Gulf Insurance Group (Gulf)',
                     insurer_aliases=['gig gulf', 'gig', 'gulf insurance group', 'axa gulf'],
                     policy_kind='travel', start_on=iso(st),
                     premium_minor=prem, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_salama_family_takaful(r):
    rd, ra = recv(r, tz='+04:00')
    st = rd - days(r.randint(0, 5))
    nm = name(r, True)
    pol = f'FT-{digits(r, 8)}'
    sa = r.choice([500000, 750000, 1000000, 1500000])
    c = amt(r, 1400, 5200)
    body = f"""
Dear {nm},

Welcome to Salama Family Takaful.

Your term life takaful certificate has been issued.

Certificate number   : {pol}
Commencement date    : {f_long(st)}
Takaful benefit (sum covered) : AED {wes(sa * 100, False)}
Annual contribution  : AED {wes(c)}

Islamic Arab Insurance Company (Salama) PJSC.
"""
    return case('policy_issued', 'AE', 'Salama <familytakaful@salama.ae>',
                'Your family takaful certificate', body, '+04:00', ra,
                ['life', 'takaful', 'term', 'uae'],
                dict(kind='policy_issued',
                     insurer='Islamic Arab Insurance Company (Salama) PJSC',
                     insurer_aliases=['salama'], policy_kind='life_term',
                     start_on=iso(st), premium_minor=c, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_digit_home(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(0, 3))
    en = add_months(st, 12) - days(1)
    nm = name(r)
    pol = f'D{digits(r, 9)}'
    prem = amt(r, 1200, 5200)
    body = f"""
Hi {first(nm)},

Your home insurance is live!

Policy: Digit Bharat Griha Raksha (home insurance)
Policy No: {pol}
Valid: {f_mon_sp(st)} - {f_mon_sp(en)}
Premium: Rs. {inr(prem)} (incl. GST)

Policy PDF attached.

Go Digit General Insurance Ltd. IRDAI Reg. No. 158.
"""
    return case('policy_issued', 'IN', 'Digit Insurance <hello@godigit.com>',
                'Your home insurance policy', body, '+05:30', ra,
                ['home', 'period'],
                dict(kind='policy_issued', insurer='Go Digit General Insurance Ltd.',
                     insurer_aliases=['digit', 'go digit'], policy_kind='home',
                     start_on=iso(st), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_zuno_car(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(0, 2))
    nm = name(r)
    pol = f'{digits(r, 4)}{r.choice(["P", "M"])}{digits(r, 9)}'
    prem = amt(r, 6500, 19000)
    body = f"""
Dear {nm},

Your Zuno car insurance policy is ready. Drive smart, save more!

Policy number       : {pol}
Policy start date   : {f_dash(st)}
Premium paid        : Rs. {inr(prem)}

Download the Zuno app to track your driving score and get rewarded at renewal.

Zuno General Insurance Limited (formerly Edelweiss General Insurance Company Limited). IRDAI Reg. No. 159.
"""
    return case('policy_issued', 'IN', 'Zuno General Insurance <care@hizuno.com>',
                'Your car insurance policy is ready', body, '+05:30', ra,
                ['motor', 'start_only'],
                dict(kind='policy_issued', insurer='Zuno General Insurance Limited',
                     insurer_aliases=['zuno', 'edelweiss general'],
                     policy_kind='motor', start_on=iso(st), premium_minor=prem,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_oriental_psu_floater(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(0, 3))
    en = add_months(st, 12) - days(1)
    nm = name(r)
    pol = f'{digits(r, 6)}/48/{rd.year + 1}/{digits(r, 4)}'
    si = r.choice([300000, 500000, 1000000])
    prem = amt(r, 9000, 26000)
    body = f"""
THE ORIENTAL INSURANCE COMPANY LIMITED

Dear {nm},

Policy Issuance Intimation

We are pleased to inform you that your Happy Family Floater Policy (health insurance) has been issued.

Policy No.        : {pol}
Period            : From {f_dot(st)} To {f_dot(en)}
Sum Insured       : Rs. {inr(si * 100, False)}
Total Premium     : Rs. {inr(prem)} (incl. GST)

The policy document is enclosed. Kindly verify the particulars.

Divisional Office, {r.choice(['Pune', 'Coimbatore', 'Lucknow', 'Thrissur'])}
The Oriental Insurance Company Limited. IRDAI Reg. No. 556.
"""
    return case('policy_issued', 'IN', 'Oriental Insurance <do@orientalinsurance.co.in>',
                'Policy issuance intimation', body, '+05:30', ra,
                ['health', 'psu', 'period'],
                dict(kind='policy_issued',
                     insurer='The Oriental Insurance Company Limited',
                     insurer_aliases=['oriental insurance', 'oriental'],
                     policy_kind='health', start_on=iso(st),
                     premium_minor=prem, currency='INR',
                     sum_insured_minor=si * 100, policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_chola_home(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(0, 3))
    en = add_months(st, 12) - days(1)
    nm = name(r)
    pol = f'{digits(r, 4)}/{digits(r, 8)}/000/00'
    prem = amt(r, 1800, 7200)
    body = f"""
Dear {nm},

Thank you for buying Chola MS Householders Package (home insurance).

Policy number    : {pol}
Period           : {f_mon(st)} to {f_mon(en)}
Premium          : Rs. {inr(prem)}

Cholamandalam MS General Insurance Company Ltd. IRDAI Reg. No. 123. Dare House, 2nd Floor, No. 2, NSC Bose Road, Chennai 600001.
"""
    return case('policy_issued', 'IN', 'Chola MS <customercare@cholams.murugappa.com>',
                'Policy document - Householders Package', body, '+05:30', ra,
                ['home', 'period', 'trailing_zeros'],
                dict(kind='policy_issued',
                     insurer='Cholamandalam MS General Insurance Company Ltd.',
                     insurer_aliases=['chola ms', 'cholamandalam'],
                     policy_kind='home', start_on=iso(st), premium_minor=prem,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_bupa_global_usd(r):
    rd, ra = recv(r, tz='+04:00')
    st = rd + days(r.randint(1, 10))
    nm = name(r, True)
    pol = f'BG{digits(r, 8)}'
    prem = amt(r, 3500, 14000)
    body = f"""
Dear {nm},

Welcome to Bupa Global.

Your international health insurance membership starts on {f_long(st)}.

Membership number: {pol}
Plan: Lifeline Gold
Annual premium: USD {wes(prem)}

Your membership certificate and table of benefits are attached.

Bupa Global is a trading name of Bupa Insurance Limited.
"""
    return case('policy_issued', 'AE', 'Bupa Global <welcome@bupaglobal.com>',
                'Welcome to Bupa Global', body, '+04:00', ra,
                ['health', 'usd', 'international'],
                dict(kind='policy_issued', insurer='Bupa Global',
                     insurer_aliases=['bupa global', 'bupa'],
                     policy_kind='health', start_on=iso(st),
                     premium_minor=prem, currency='USD',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_galaxy_health(r):
    rd, ra = recv(r)
    st = rd + days(r.randint(0, 3))
    en = add_months(st, 12) - days(1)
    nm = name(r)
    pol = f'GHI/{digits(r, 4)}/{digits(r, 7)}'
    si = r.choice([(500000, 'Rs. 5 Lakhs'), (1000000, 'Rs. 10 Lakhs'), (2000000, 'Rs. 20 Lakhs')])
    prem = amt(r, 11000, 31000)
    body = f"""
Dear {nm},

Your Galaxy Promise health insurance policy is issued.

Policy number : {pol}
Policy period : {f_slash(st)} to {f_slash(en)}
Sum insured   : {si[1]}
Premium       : Rs. {inr(prem)} (incl. GST)

Galaxy Health Insurance Company Limited, Chennai. IRDAI Reg. No. 172.
"""
    return case('policy_issued', 'IN', 'Galaxy Health Insurance <care@galaxyhealth.com>',
                'Policy issued', body, '+05:30', ra,
                ['health', 'period', 'si_words'],
                dict(kind='policy_issued',
                     insurer='Galaxy Health Insurance Company Limited',
                     insurer_aliases=['galaxy health', 'galaxy'],
                     policy_kind='health', start_on=iso(st),
                     premium_minor=prem, currency='INR',
                     sum_insured_minor=si[0] * 100, policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_liva_renewed_motor(r):
    rd, ra = recv(r, tz='+04:00')
    st = rd + days(r.randint(0, 4))
    en = add_months(st, 12) - days(1)
    nm = name(r, True)
    pol = f'P{digits(r, 2)}-MTR-{digits(r, 7)}'
    prem = amt(r, 1100, 3600)
    body = f"""
Dear {nm},

Your motor policy has been renewed. Thank you for staying with Liva.

Policy number  : {pol}
Cover period   : {f_us(st)} to {f_us(en)}
Total premium paid : AED {wes(prem)} (VAT included)

Your renewed policy schedule is attached.

Liva Insurance (formerly RSA Insurance Middle East), Dubai, UAE.
"""
    return case('policy_issued', 'AE', 'Liva Insurance <motor@livainsurance.ae>',
                'Your motor policy is renewed', body, '+04:00', ra,
                ['motor', 'renewed_schedule', 'uae'],
                dict(kind='policy_issued', kind_alt='premium_paid',
                     insurer='Liva Insurance', insurer_aliases=['liva', 'rsa'],
                     policy_kind='motor', start_on=iso(st),
                     premium_minor=prem, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_bandhan_term(r):
    rd, ra = recv(r)
    st = rd - days(r.randint(1, 5))
    nm = name(r)
    pol = f'BL{digits(r, 8)}'
    sa = r.choice([5000000, 7500000, 10000000])
    prem = amt(r, 9000, 24000)
    body = f"""
Dear {nm},

Your iTerm Prime term insurance policy is issued.

Policy number      : {pol}
Policy start date  : {f_mon_sp(st)}
Sum assured        : Rs. {inr(sa * 100, False)}
Premium            : Rs. {inr(prem)} yearly

Bandhan Life Insurance Limited (formerly Aegon Life Insurance Company Limited). IRDAI Reg. No. 138.
"""
    return case('policy_issued', 'IN', 'Bandhan Life <care@bandhanlife.com>',
                'Policy issued', body, '+05:30', ra,
                ['life', 'term', 'sum_assured'],
                dict(kind='policy_issued', insurer='Bandhan Life Insurance Limited',
                     insurer_aliases=['bandhan life', 'aegon life'],
                     policy_kind='life_term', start_on=iso(st),
                     premium_minor=prem, currency='INR',
                     sum_insured_minor=sa * 100, policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_absli_savings(r):
    rd, ra = recv(r)
    st = rd - days(r.randint(2, 9))
    nxt = add_months(st, 12)
    nm = name(r)
    pol = f'00{digits(r, 7)}'
    prem = amt(r, 30000, 150000, paise=False, step=1000)
    body = f"""
Dear {nm},

Thank you for choosing ABSLI Assured Savings Plan, a non-linked savings plan.

Policy number        : {pol}
Policy issue date    : {f_slash(st)}
Annualised premium   : Rs. {inr(prem)}
Next premium due     : {f_slash(nxt)}

Your policy kit is on its way. The e-policy is attached.

Aditya Birla Sun Life Insurance Company Limited. IRDAI Reg. No. 109.
"""
    return case('policy_issued', 'IN', 'ABSLI <care.lifeinsurance@adityabirlacapital.com>',
                'Your policy is issued', body, '+05:30', ra,
                ['life', 'next_due'],
                dict(kind='policy_issued',
                     insurer='Aditya Birla Sun Life Insurance Company Limited',
                     insurer_aliases=['aditya birla sun life', 'absli', 'aditya birla'],
                     policy_kind='life_savings', start_on=iso(st),
                     renews_on=iso(nxt), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_magma_dealer_two_wheeler(r):
    rd, ra = recv(r)
    st = rd
    en = add_months(st, 12) - days(1)
    nm = name(r)
    pol = f'P{digits(r, 4)}{digits(r, 8)}'
    prem = amt(r, 1600, 4200)
    body = f"""
Dear {nm},

Congratulations on your new {r.choice(['Honda Shine', 'TVS Raider', 'Suzuki Access 125', 'Hero Splendor Plus'])}! Your two wheeler insurance policy has been issued by Magma General Insurance through {r.choice(['Sai Motors', 'Shree Ganesh Honda', 'Kerala Autos'])}.

Policy No.  : {pol}
Valid from  : {f_slash(st)}
Valid to    : {f_slash(en)}
Premium     : Rs. {inr(prem)}

Magma General Insurance Limited (formerly Magma HDI General Insurance Company Limited). IRDAI Reg. No. 149.
"""
    return case('policy_issued', 'IN', 'Magma General Insurance <customercare@magmainsurance.com>',
                'Two wheeler policy issued', body, '+05:30', ra,
                ['motor', 'two_wheeler', 'period', 'dealer'],
                dict(kind='policy_issued',
                     insurer='Magma General Insurance Limited',
                     insurer_aliases=['magma'], policy_kind='motor',
                     start_on=iso(st), premium_minor=prem, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('policy_issued', 1)
def iss_watania_motor_short(r):
    rd, ra = recv(r, tz='+04:00')
    st = rd + days(r.randint(0, 2))
    nm = name(r, True)
    pol = f'WTI/M/{digits(r, 7)}'
    prem = amt(r, 750, 2400)
    body = f"""
Dear {nm},

Your third party motor insurance policy {pol} is issued and effective from {f_slash(st)}.

Premium: AED {wes(prem)} (incl. VAT)

Your policy and RTA insurance certificate are attached.

Watania International Holding PJSC
"""
    return case('policy_issued', 'AE', 'Watania International <motor@watania.ae>',
                'Motor policy issued', body, '+04:00', ra,
                ['motor', 'uae', 'short'],
                dict(kind='policy_issued', insurer='Watania International Holding PJSC',
                     insurer_aliases=['watania'], policy_kind='motor',
                     start_on=iso(st), premium_minor=prem, currency='AED',
                     policy_last4=last4(pol)))


# ------------------------------------------------------------- claim_update

HOSP_IN = ['Aster Medcity, Kochi', 'Manipal Hospital, Old Airport Road, Bengaluru',
           'Kokilaben Dhirubhai Ambani Hospital, Mumbai', 'Apollo Hospitals, Greams Road, Chennai',
           'Ruby Hall Clinic, Pune', 'Fortis Hospital, Mulund', 'KIMS Hospital, Secunderabad',
           'Jaslok Hospital, Mumbai', 'Amrita Hospital, Faridabad']
HOSP_AE = ['Mediclinic City Hospital', 'Aster Hospital Mankhool', 'NMC Royal Hospital, DIP',
           'Saudi German Hospital Dubai', 'Burjeel Hospital, Abu Dhabi', 'Prime Hospital, Garhoud',
           'Thumbay Hospital, Ajman', 'King\'s College Hospital Dubai']


@ins_pos('claim_update', 1)
def clm_heritage_preauth_approved(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 6)}{rd.year % 100}{digits(r, 2)}{digits(r, 8)}'
    appr = amt(r, 40000, 180000, paise=False, step=500)
    body = f"""
CASHLESS AUTHORISATION LETTER

To: The Medical Superintendent, {r.choice(HOSP_IN)}
Cc: {nm} (Patient / Insured)

Heritage Health Insurance TPA Pvt. Ltd., on behalf of United India Insurance Company Limited

Claim / CCN No.   : HHT{digits(r, 9)}
Policy No.        : {pol}
Patient name      : {nm}
Ailment           : {r.choice(['Acute appendicitis', 'Cataract (right eye)', 'Fracture of radius', 'Dengue fever'])}
Date of admission : {f_slash(rd - days(r.randint(0, 2)))}

We are pleased to authorise cashless treatment for an amount of Rs. {inr(appr)} (initial approval) subject to the terms and conditions of the policy. Non-medical items and amounts in excess of policy limits shall be collected from the patient directly.

Authorised signatory, Heritage Health TPA
"""
    return case('claim_update', 'IN', 'Heritage Health TPA <cashless@heritagehealthtpa.com>',
                f'Cashless authorisation - {nm}', body, '+05:30', ra,
                ['health', 'tpa', 'cashless', 'approved'],
                dict(kind='claim_update',
                     insurer='United India Insurance Company Limited',
                     insurer_aliases=['united india'],
                     claim_status='approved', claim_amount_minor=appr,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_healthindia_paid_deductions(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 4)}{digits(r, 4)}{rd.year % 100}{digits(r, 10)}'
    claimed = amt(r, 60000, 220000, paise=False)
    ded = amt(r, 3000, 18000, paise=False)
    paid = claimed - ded
    body = f"""
Dear {nm},

Settlement of your reimbursement claim

Health India Insurance TPA Services Pvt. Ltd. is processing this claim on behalf of The New India Assurance Co. Ltd.

Claim no.          : HI{digits(r, 10)}
Policy no.         : {pol}
Amount claimed     : Rs. {inr(claimed)}
Deductions         : Rs. {inr(ded)} (non-payable consumables and room rent difference)
Amount settled     : Rs. {inr(paid)}
UTR / NEFT ref     : SBIN{digits(r, 12)}
Date of payment    : {f_dash(rd)}

The settled amount has been credited to your bank account ending {digits(r, 4)}.

Health India Insurance TPA Services Pvt. Ltd., Mumbai.
"""
    return case('claim_update', 'IN', 'Health India TPA <claims@healthindiatpa.com>',
                'Claim settled', body, '+05:30', ra,
                ['health', 'tpa', 'paid', 'deductions'],
                dict(kind='claim_update',
                     insurer='The New India Assurance Co. Ltd.',
                     insurer_aliases=['new india'],
                     claim_status='paid', claim_amount_minor=paid,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_star_info_request(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'P/{r.choice(["141113", "211200"])}/01/{rd.year}/{digits(r, 6)}'
    claimed = amt(r, 25000, 140000, paise=False)
    body = f"""
Dear {nm},

Claim intimation no.: CLI/{rd.year % 100}{rd.year % 100 + 1}/{digits(r, 6)}/{digits(r, 7)}
Policy no.: {pol}
Claimed amount: Rs. {inr(claimed)}

We have received your reimbursement claim. To process it, we need the following documents:

1. Original discharge summary
2. Final hospital bill with break-up
3. Investigation reports supporting the diagnosis
4. Cancelled cheque of the proposer

Please upload them within 15 days at starhealth.in/claims or send them to our office. If we do not receive the documents, the claim will be closed.

Star Health and Allied Insurance Co. Ltd. (In-house claims settlement, no TPA)
"""
    return case('claim_update', 'IN', 'Star Health Claims <claims.query@starhealth.in>',
                'Documents required for your claim', body, '+05:30', ra,
                ['health', 'info_requested'],
                dict(kind='claim_update',
                     insurer='Star Health and Allied Insurance Co. Ltd.',
                     insurer_aliases=['star health'],
                     claim_status='info_requested', claim_amount_minor=claimed,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_care_rejected(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 8)
    claimed = amt(r, 18000, 95000)
    body = f"""
Dear {nm},

We regret to inform you that your claim has been repudiated.

Claim number   : {digits(r, 8)}
Policy number  : {pol}
Claimed amount : Rs. {inr(claimed)}

Reason: The treatment relates to a pre-existing disease (diabetes mellitus) declared at proposal stage, which is covered only after completion of the 36 month waiting period under the policy.

If you are not satisfied, you may write to our Grievance Redressal Officer or approach the Insurance Ombudsman.

Care Health Insurance Limited
"""
    return case('claim_update', 'IN', 'Care Health Insurance <claims@careinsurance.com>',
                'Claim decision', body, '+05:30', ra,
                ['health', 'rejected', 'repudiated_word'],
                dict(kind='claim_update', insurer='Care Health Insurance Limited',
                     insurer_aliases=['care health', 'care insurance'],
                     claim_status='rejected', claim_amount_minor=claimed,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_icici_motor_registered(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'3001/{r.randint(200000000, 299999999)}/00/{r.randint(100, 999)}'
    est = amt(r, 12000, 85000, paise=False)
    body = f"""
Dear {nm},

Your motor claim has been registered.

Claim number   : MOT{digits(r, 10)}
Policy number  : {pol}
Vehicle        : {reg_in(r)}
Date of loss   : {f_mon(rd - days(r.randint(1, 3)))}
Amount claimed : Rs. {inr(est)}
Garage         : {r.choice(['Autobahn Hyundai, Wakad', 'Kun Hyundai, Guindy', 'Popular Maruti, Edappally', 'Fortpoint Skoda, Thane'])}

A surveyor will be assigned within 24 hours. Track the claim on the IL TakeCare app.

ICICI Lombard General Insurance Company Limited
"""
    return case('claim_update', 'IN', 'ICICI Lombard Claims <motorclaims@icicilombard.com>',
                'Car insurance claim registered', body, '+05:30', ra,
                ['motor', 'submitted', 'claim_word'],
                dict(kind='claim_update',
                     insurer='ICICI Lombard General Insurance Company Limited',
                     insurer_aliases=['icici lombard'], policy_kind='motor',
                     claim_status='submitted', claim_amount_minor=est,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_inayah_approved_uae(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    member = f'{digits(r, 3)}-{digits(r, 6)}-{digits(r, 2)}'
    appr = amt(r, 800, 14000)
    body = f"""
Dear {nm},

Pre-approval status: APPROVED

Inayah TPA, on behalf of Dubai Insurance Company (P.S.C.)

Request reference : PA{digits(r, 9)}
Member ID         : {member}
Provider          : {r.choice(HOSP_AE)}
Service           : {r.choice(['MRI lumbar spine', 'Day case knee arthroscopy', 'Upper GI endoscopy', 'Physiotherapy (10 sessions)'])}
Approved amount   : AED {wes(appr)}

Co-payment as per your plan applies at the provider.

Inayah TPA LLC, Dubai
"""
    return case('claim_update', 'AE', 'Inayah TPA <preapprovals@inayah.ae>',
                'Pre-approval approved', body, '+04:00', ra,
                ['health', 'tpa', 'approved', 'no_policy_number', 'uae'],
                dict(kind='claim_update', insurer='Dubai Insurance Company (P.S.C.)',
                     insurer_aliases=['dubai insurance'],
                     claim_status='approved', claim_amount_minor=appr,
                     currency='AED'))


@ins_pos('claim_update', 1)
def clm_aafiya_paid_copay(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    ins = r.choice([('Al Sagr National Insurance Company', ['al sagr'], 'ALS'),
                    ('National General Insurance Co. (PJSC)', ['national general', 'ngi'], 'NGI')])
    pol = f'{ins[2]}/HC/{digits(r, 6)}'
    claimed = amt(r, 600, 5200)
    paid = int(round(claimed * 0.8))
    body = f"""
Dear {nm},

Aafiya TPA - Reimbursement claim paid

We have processed your claim on behalf of {ins[0]}.

Claim no.         : RC-{digits(r, 8)}
Policy no.        : {pol}
Amount claimed    : AED {wes(claimed)}
Co-insurance 20%  : AED {wes(claimed - paid)}
Amount paid       : AED {wes(paid)}
Paid on           : {f_slash(rd)} by bank transfer

Aafiya TPA, Dubai Healthcare City
"""
    return case('claim_update', 'AE', 'Aafiya TPA <claims@aafiya.ae>',
                'Reimbursement claim paid', body, '+04:00', ra,
                ['health', 'tpa', 'paid', 'copay', 'uae'],
                dict(kind='claim_update', insurer=ins[0], insurer_aliases=ins[1],
                     claim_status='paid', claim_amount_minor=paid,
                     currency='AED', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_madallah_submitted_member_only(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    claimed = amt(r, 350, 3800)
    body = f"""
Dear {nm},

We have received your reimbursement claim.

Claim reference : AMC{digits(r, 8)}
Member number   : {digits(r, 10)}
Insurer         : Al Buhaira National Insurance Company
Amount claimed  : AED {wes(claimed)}
Received on     : {f_mon_sp(rd)}

Claims are normally processed within 30 days. We will contact you if we need anything else.

Al Madallah Healthcare Management, Abu Dhabi
"""
    return case('claim_update', 'AE', 'Al Madallah <claims@almadallah.ae>',
                'Claim received', body, '+04:00', ra,
                ['health', 'tpa', 'submitted', 'member_only', 'uae'],
                dict(kind='claim_update',
                     insurer='Al Buhaira National Insurance Company',
                     insurer_aliases=['al buhaira'],
                     claim_status='submitted', claim_amount_minor=claimed,
                     currency='AED'))


@ins_pos('claim_update', 1)
def clm_sukoon_motor_repair_approved(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'P/10/{rd.year}/MCP/{digits(r, 7)}'
    appr = amt(r, 2200, 18000)
    body = f"""
Dear {nm},

Your motor claim is approved

Claim no.      : MC{digits(r, 9)}
Policy no.     : {pol}
Repair approved: AED {wes(appr)}
Garage         : {r.choice(['Al Futtaim Auto Centre, Al Quoz', 'Al Tayer Motors Body Shop', 'Arabian Automobiles, Al Qusais'])}

The garage has been informed and will start repairs. Please pay the excess of AED {r.choice([250, 350, 500])} at vehicle delivery.

Sukoon Insurance PJSC
"""
    return case('claim_update', 'AE', 'Sukoon Claims <motorclaims@sukoon.com>',
                'Motor claim approved', body, '+04:00', ra,
                ['motor', 'approved', 'uae'],
                dict(kind='claim_update', insurer='Sukoon Insurance PJSC',
                     insurer_aliases=['sukoon', 'oman insurance'],
                     policy_kind='motor', claim_status='approved',
                     claim_amount_minor=appr, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_tataaig_travel_paid_inr(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{r.choice(["4800", "4810"])}{digits(r, 6)}'
    usd = amt(r, 300, 2400)
    inr_paid = int(round(usd * 83.2 / 100)) * 100
    body = f"""
Dear {nm},

Your travel insurance claim has been settled.

Claim number      : TR{digits(r, 8)}
Policy number     : {pol}
Bills submitted   : USD {wes(usd)} (outpatient treatment in {r.choice(['Paris', 'Zurich', 'Tokyo', 'London'])})
Amount paid to you: Rs. {inr(inr_paid)} (converted at the rate on the date of loss)
Paid on           : {f_mon(rd)}

Tata AIG General Insurance Company Limited
"""
    return case('claim_update', 'IN', 'Tata AIG Claims <travelclaims@tataaig.com>',
                'Travel claim settled', body, '+05:30', ra,
                ['travel', 'paid', 'two_currencies'],
                dict(kind='claim_update',
                     insurer='Tata AIG General Insurance Company Limited',
                     insurer_aliases=['tata aig'], policy_kind='travel',
                     claim_status='paid', claim_amount_minor=inr_paid,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_vipul_intimation_member_only(r):
    rd, ra = recv(r)
    nm = name(r)
    claimed = amt(r, 30000, 160000, paise=False)
    body = f"""
Dear {nm},

Claim intimation acknowledged

Vipul MedCorp Insurance TPA Pvt. Ltd. (for Oriental Insurance)

Claim ID       : VMC/{rd.year}/{digits(r, 7)}
Member ID      : VMC{digits(r, 9)}
Hospital       : {r.choice(HOSP_IN)}
Estimated amount claimed : Rs. {inr(claimed)}

Please submit all original documents within 30 days of discharge.

Vipul MedCorp Insurance TPA, Gurugram
"""
    return case('claim_update', 'IN', 'Vipul MedCorp TPA <intimation@vipulmedcorp.com>',
                'Claim intimation acknowledged', body, '+05:30', ra,
                ['health', 'tpa', 'submitted', 'member_only'],
                dict(kind='claim_update',
                     insurer='The Oriental Insurance Company Limited',
                     insurer_aliases=['oriental insurance', 'oriental'],
                     claim_status='submitted', claim_amount_minor=claimed,
                     currency='INR'))


@ins_pos('claim_update', 1)
def clm_digit_car_paid(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'D{digits(r, 9)}'
    paid = amt(r, 9000, 70000)
    body = f"""
Hi {first(nm)},

Good news! Your car insurance claim is settled.

Claim number: CL{digits(r, 9)}
Policy number: {pol}
Amount paid: Rs. {inr(paid)} (paid directly to the garage)
Settled on: {f_long(rd)}

Rate your experience: digit.link/feedback

Go Digit General Insurance Ltd.
"""
    return case('claim_update', 'IN', 'Digit Claims <claims@godigit.com>',
                'Claim settled', body, '+05:30', ra,
                ['motor', 'paid'],
                dict(kind='claim_update', insurer='Go Digit General Insurance Ltd.',
                     insurer_aliases=['digit', 'go digit'], policy_kind='motor',
                     claim_status='paid', claim_amount_minor=paid,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_park_rejected(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 6)}/48/{rd.year}/{digits(r, 4)}'
    claimed = amt(r, 12000, 70000)
    body = f"""
Dear Sir/Madam,

Re: Claim of {nm} under Policy No. {pol}, Oriental Insurance

Park Mediclaim Insurance TPA Pvt. Ltd. regrets that the above claim for Rs. {inr(claimed)} is not payable, as hospitalisation was primarily for diagnostic purposes only, which is excluded under the policy.

Claim No.: PM{digits(r, 9)}

Park Mediclaim Insurance TPA Pvt. Ltd., New Delhi
"""
    return case('claim_update', 'IN', 'Park Mediclaim TPA <claims@parkmediclaim.co.in>',
                'Claim not payable', body, '+05:30', ra,
                ['health', 'tpa', 'rejected', 'not_payable_word'],
                dict(kind='claim_update',
                     insurer='The Oriental Insurance Company Limited',
                     insurer_aliases=['oriental insurance', 'oriental'],
                     claim_status='rejected', claim_amount_minor=claimed,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_bajaj_health_approved(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'OG-{rd.year % 100}-{digits(r, 4)}-8403-{digits(r, 8)}'
    claimed = amt(r, 30000, 150000, paise=False)
    appr = claimed - amt(r, 1000, 9000, paise=False)
    body = f"""
Dear {nm},

Your health insurance reimbursement claim has been approved.

Claim number     : {digits(r, 8)}
Policy number    : {pol}
Claimed amount   : Rs. {inr(claimed)}
Approved amount  : Rs. {inr(appr)}

The approved amount will be credited to your registered bank account within 7 working days.

Bajaj General Insurance Limited (Health Administration Team, in-house)
"""
    return case('claim_update', 'IN', 'Bajaj General Insurance <hat@bajajgeneral.in>',
                'Claim approved', body, '+05:30', ra,
                ['health', 'approved'],
                dict(kind='claim_update', insurer='Bajaj General Insurance Limited',
                     insurer_aliases=['bajaj general', 'bajaj allianz', 'bajaj'],
                     policy_kind='health', claim_status='approved',
                     claim_amount_minor=appr, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_hdfcergo_deficiency(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'2805 {digits(r, 4)} {digits(r, 4)} {digits(r, 4)} 000'
    claimed = amt(r, 20000, 110000, paise=False)
    body = f"""
Dear {nm},

Claim deficiency letter

Claim no.: RR-HS{rd.year % 100}-{digits(r, 8)}
Policy no.: {pol}
Amount claimed: Rs. {inr(claimed)}

We need the following to process your claim:
- Indoor case papers
- Pharmacy bills with prescriptions

Please submit within 30 days.

HDFC ERGO General Insurance Company Limited
"""
    return case('claim_update', 'IN', 'HDFC ERGO Claims <healthclaims@hdfcergo.com>',
                'Pending documents for your claim', body, '+05:30', ra,
                ['health', 'info_requested', 'deficiency_word'],
                dict(kind='claim_update',
                     insurer='HDFC ERGO General Insurance Company Limited',
                     insurer_aliases=['hdfc ergo'], claim_status='info_requested',
                     claim_amount_minor=claimed, currency='INR',
                     policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_daman_paid(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'{digits(r, 4)}/{rd.year}/{digits(r, 5)}'
    paid = amt(r, 250, 3600)
    body = f"""
Dear {nm},

Your claim {digits(r, 9)} under policy {pol} has been paid. AED {wes(paid)} was transferred to your bank account on {f_slash(rd)}.

The National Health Insurance Company - Daman PJSC
"""
    return case('claim_update', 'AE', 'Daman <claims@damanhealth.ae>',
                'Claim paid', body, '+04:00', ra,
                ['health', 'paid', 'short', 'uae'],
                dict(kind='claim_update',
                     insurer='The National Health Insurance Company - Daman PJSC',
                     insurer_aliases=['daman'], claim_status='paid',
                     claim_amount_minor=paid, currency='AED',
                     policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_ericson_final_approval(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 4)}{digits(r, 4)}{rd.year % 100}{digits(r, 10)}'
    appr = amt(r, 45000, 260000, paise=False)
    body = f"""
Dear {nm},

Final cashless approval

Ericson Insurance TPA Pvt. Ltd. has issued the final authorisation for your hospitalisation on behalf of National Insurance Company Limited.

Policy No.        : {pol}
CCN               : ER{digits(r, 9)}
Final approved amount : Rs. {inr(appr)}
Hospital          : {r.choice(HOSP_IN)}

You may complete the discharge formalities.

Ericson Insurance TPA Pvt. Ltd., Pune
"""
    return case('claim_update', 'IN', 'Ericson TPA <cashless@ericsontpa.com>',
                'Final cashless approval', body, '+05:30', ra,
                ['health', 'tpa', 'approved', 'final'],
                dict(kind='claim_update',
                     insurer='National Insurance Company Limited',
                     insurer_aliases=['national insurance'],
                     claim_status='approved', claim_amount_minor=appr,
                     currency='INR', policy_last4=last4(pol)))


@ins_pos('claim_update', 1)
def clm_niva_sms_paid(r):
    rd, ra = recv(r)
    pol = digits(r, 14)
    paid = amt(r, 8000, 90000, paise=False)
    body = f"""
Your claim {digits(r, 8)} on policy {pol} is settled. Rs.{inr(paid, False)} credited to your a/c on {f_mon2(rd)}. -Niva Bupa Health Insurance
"""
    return case('claim_update', 'IN', 'Niva Bupa <alerts@nivabupa.com>',
                'Claim settled', body, '+05:30', ra,
                ['health', 'paid', 'sms_style'],
                dict(kind='claim_update',
                     insurer='Niva Bupa Health Insurance Company Limited',
                     insurer_aliases=['niva bupa', 'niva'],
                     claim_status='paid', claim_amount_minor=paid,
                     currency='INR', policy_last4=last4(pol)))


# ------------------------------------------------------------- policy_ended

@ins_pos('policy_ended', 1)
def end_tataaia_freelook(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'U{digits(r, 9)}'
    refund = amt(r, 8000, 60000)
    body = f"""
Dear {nm},

Free look cancellation processed

As requested, your policy {pol} (Tata AIA Smart Value Income Plan) has been cancelled under the free look provision.

Refund amount : Rs. {inr(refund)} (premium less stamp duty and medical examination charges)
Credited on   : {f_mon(rd)}

We are sorry to see you go.

Tata AIA Life Insurance Company Limited
"""
    return case('policy_ended', 'IN', 'Tata AIA Life <customercare@tataaia.com>',
                'Free look cancellation processed', body, '+05:30', ra,
                ['life', 'cancelled', 'free_look', 'refund'],
                dict(kind='policy_ended',
                     insurer='Tata AIA Life Insurance Company Limited',
                     insurer_aliases=['tata aia'], end_reason='cancelled',
                     policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_hdfclife_surrender(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 8)
    sv = amt(r, 60000, 900000)
    body = f"""
Dear {nm},

Surrender request processed

Policy number      : {pol}
Plan               : HDFC Life Click 2 Invest (ULIP)
Surrender value    : Rs. {inr(sv)}
Date of payout     : {f_long(rd)}

The surrender value has been credited to your bank account. With this payout, the policy stands terminated and no further benefits are payable.

HDFC Life Insurance Company Limited
"""
    return case('policy_ended', 'IN', 'HDFC Life <service@hdfclife.com>',
                f'Surrender of policy {pol}', body, '+05:30', ra,
                ['life', 'surrendered'],
                dict(kind='policy_ended',
                     insurer='HDFC Life Insurance Company Limited',
                     insurer_aliases=['hdfc life'], end_reason='surrendered',
                     policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_sukoon_car_sold(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'P/10/{rd.year}/MCP/{digits(r, 7)}'
    refund = amt(r, 200, 1400)
    body = f"""
Dear {nm},

Following the sale of your vehicle, your motor policy {pol} has been cancelled with effect from {f_slash(rd - days(r.randint(1, 6)))}.

A pro-rata refund of AED {wes(refund)} will be credited to your card within 14 working days.

Sukoon Insurance PJSC
"""
    return case('policy_ended', 'AE', 'Sukoon Insurance <motor@sukoon.com>',
                'Policy cancellation confirmation', body, '+04:00', ra,
                ['motor', 'cancelled', 'vehicle_sold', 'uae'],
                dict(kind='policy_ended', insurer='Sukoon Insurance PJSC',
                     insurer_aliases=['sukoon', 'oman insurance'],
                     policy_kind='motor', end_reason='cancelled',
                     policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_term_lapsed_final(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 8)}'
    due = rd - days(r.randint(35, 60))
    body = f"""
Dear {nm},

Your policy has lapsed

The premium of your term insurance policy {pol} (Canara HSBC iSelect Smart360 Term Plan) due on {f_mon(due)} was not received within the grace period. The policy has lapsed and the life cover has ended.

Canara HSBC Life Insurance Company Limited. IRDAI Reg. No. 136.
"""
    return case('policy_ended', 'IN', 'Canara HSBC Life <customerservice@canarahsbclife.in>',
                'Policy lapsed', body, '+05:30', ra,
                ['life', 'term', 'lapsed'],
                dict(kind='policy_ended',
                     insurer='Canara HSBC Life Insurance Company Limited',
                     insurer_aliases=['canara hsbc life', 'canara hsbc'],
                     policy_kind='life_term', end_reason='lapsed',
                     policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_niva_cancel_request(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 14)
    body = f"""
Dear {nm},

As per your request, your health insurance policy {pol} has been cancelled with effect from {f_dash(rd)}. The refund, if any, will be processed as per the policy terms within 7 working days.

Niva Bupa Health Insurance Company Limited
"""
    return case('policy_ended', 'IN', 'Niva Bupa <customercare@nivabupa.com>',
                'Policy cancellation', body, '+05:30', ra,
                ['health', 'cancelled'],
                dict(kind='policy_ended',
                     insurer='Niva Bupa Health Insurance Company Limited',
                     insurer_aliases=['niva bupa', 'niva'], policy_kind='health',
                     end_reason='cancelled', policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_uae_health_nonpayment(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'DIC/MED/{rd.year}/{digits(r, 5)}'
    body = f"""
Dear {nm},

Notice of cancellation

As the instalment due on {f_slash(rd - days(r.randint(31, 45)))} remains unpaid despite our reminders, your medical insurance policy {pol} has been cancelled with effect from {f_slash(rd)}. Your medical card is no longer valid. Please arrange alternative cover to comply with DHA regulations.

Dubai Insurance Company (P.S.C.)
"""
    return case('policy_ended', 'AE', 'Dubai Insurance <medical@dubins.ae>',
                'Notice of cancellation', body, '+04:00', ra,
                ['health', 'cancelled', 'non_payment', 'uae'],
                dict(kind='policy_ended', insurer='Dubai Insurance Company (P.S.C.)',
                     insurer_aliases=['dubai insurance'], policy_kind='health',
                     end_reason='cancelled', policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_lic_surrender(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 9)
    sv = amt(r, 40000, 400000)
    body = f"""
LIFE INSURANCE CORPORATION OF INDIA

Dear {nm.upper()},

POLICY NO. {pol} - SURRENDER

The surrender value of Rs. {inr(sv)} under the above policy has been paid through NEFT on {f_slash(rd)}. The policy stands surrendered and all benefits under it cease.

Branch Manager
"""
    return case('policy_ended', 'IN', 'LIC of India <bo{0}@licindia.com>'.format(r.randint(100, 999)),
                f'Surrender payment - Policy {pol}', body, '+05:30', ra,
                ['life', 'lic', 'surrendered', 'all_caps'],
                dict(kind='policy_ended',
                     insurer='Life Insurance Corporation of India',
                     insurer_aliases=['lic', 'life insurance corporation'],
                     end_reason='surrendered', policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_travel_trip_cancel(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 4)}/{digits(r, 8)}/00/000'
    refund = amt(r, 900, 4500)
    body = f"""
Dear {nm},

Your travel insurance policy {pol} has been cancelled as your trip did not take place. A refund of Rs. {inr(refund)} will reach your account in 5 to 7 working days.

ICICI Lombard General Insurance Company Limited
"""
    return case('policy_ended', 'IN', 'ICICI Lombard <customersupport@icicilombard.com>',
                'Travel policy cancelled', body, '+05:30', ra,
                ['travel', 'cancelled', 'refund'],
                dict(kind='policy_ended',
                     insurer='ICICI Lombard General Insurance Company Limited',
                     insurer_aliases=['icici lombard'], policy_kind='travel',
                     end_reason='cancelled', policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_home_mortgage_closed(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'HB-{digits(r, 7)}'
    body = f"""
Dear {nm},

Following the closure of your home loan, the home insurance policy {pol} assigned to Mashreq has been cancelled at your request with effect from {f_long(rd)}.

Insurer: Oman Insurance Company (now Sukoon Insurance PJSC)

Mashreq Bank PSC, Bancassurance Operations
"""
    return case('policy_ended', 'AE', 'Mashreq <bancassurance@mashreq.com>',
                'Home insurance cancelled', body, '+04:00', ra,
                ['home', 'cancelled', 'bank_sells_insurer', 'uae'],
                dict(kind='policy_ended', insurer='Sukoon Insurance PJSC',
                     insurer_aliases=['sukoon', 'oman insurance'],
                     policy_kind='home', end_reason='cancelled',
                     policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_bajajlife_ulip_surrender(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = '0' + digits(r, 8)
    fv = amt(r, 90000, 700000)
    body = f"""
Dear {nm},

Your request to surrender policy no. {pol} (Bajaj Allianz Life Goal Assure, a unit linked plan) has been processed. Fund value of Rs. {inr(fv)} has been paid out on {f_mon_sp(rd)} and the policy is now closed.

Bajaj Allianz Life Insurance Co. Ltd.
"""
    return case('policy_ended', 'IN', 'Bajaj Life <customercare@bajajlife.com>',
                'Surrender processed', body, '+05:30', ra,
                ['life', 'surrendered', 'ulip'],
                dict(kind='policy_ended', insurer='Bajaj Allianz Life Insurance Co. Ltd.',
                     insurer_aliases=['bajaj allianz life', 'bajaj life', 'bajaj allianz'],
                     end_reason='surrendered', policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_motor_duplicate_cancel(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = f'{digits(r, 4)}{r.choice(["MT", "PC"])}{digits(r, 8)}'
    body = f"""
Dear {nm},

We have cancelled your car insurance policy {pol} as you informed us that the vehicle is already insured under another policy (duplicate cover). The premium will be refunded in full within 7 days.

Zurich Kotak General Insurance Company (India) Limited
"""
    return case('policy_ended', 'IN', 'Zurich Kotak General Insurance <care@zurichkotak.com>',
                'Policy cancelled - duplicate cover', body, '+05:30', ra,
                ['motor', 'cancelled', 'duplicate'],
                dict(kind='policy_ended',
                     insurer='Zurich Kotak General Insurance Company (India) Limited',
                     insurer_aliases=['zurich kotak', 'kotak'], policy_kind='motor',
                     end_reason='cancelled', policy_last4=last4(pol)))


@ins_pos('policy_ended', 1)
def end_zurich_intl_lapsed(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    pol = f'{digits(r, 2)}-{digits(r, 7)}'
    body = f"""
Dear {nm},

We have not received the outstanding premiums on your Zurich Futura life protection policy {pol}. As the 60 day grace period ended on {f_mon_sp(rd - days(r.randint(2, 10)))}, the policy has lapsed without value and cover has ceased.

Zurich International Life Limited, Dubai branch
"""
    return case('policy_ended', 'AE', 'Zurich International Life <client.services@zurich.ae>',
                'Policy lapsed', body, '+04:00', ra,
                ['life', 'lapsed', 'uae'],
                dict(kind='policy_ended', insurer='Zurich International Life Limited',
                     insurer_aliases=['zurich international', 'zurich'],
                     end_reason='lapsed', policy_last4=last4(pol)))


# ==========================================================================
# INSURANCE NEGATIVES (no insurance fact to record)
# ==========================================================================

INS_NEG = []


def ins_neg(source, n=1):
    def deco(f):
        INS_NEG.append((source, f, n))
        return f
    return deco


def neg(source, country, frm, subject, body, tz, ra, tags):
    return case(source, country, frm, subject, body, tz, ra, tags, None)


@ins_neg('neg_topup_ad', 2)
def n_topup_ad(r):
    rd, ra = recv(r)
    nm = name(r)
    p = r.choice([399, 449, 499, 549])
    body = f"""
Hi {first(nm)},

Medical inflation in India is running at 14% a year. Is your current health cover enough?

Add a Care Supreme super top-up and boost your cover by Rs. 50 Lakh, starting at just Rs. {p}/month*.

- No medical tests up to age 55
- Covers 540+ day care procedures
- Lifetime renewability

Get a quote in 30 seconds: careinsurance.com/topup

*Premium for a 30 year old, Rs. 5 Lakh deductible, excluding GST. T&C apply.
Care Health Insurance Limited. IRDAI Reg. No. 148. {IRDAI_FOOT}
To unsubscribe, click here.
"""
    return neg('neg_topup_ad', 'IN', 'Care Health Insurance <offers@careinsurance.com>',
               r.choice(['Is Rs. 5 Lakh cover enough in 2027?', 'Boost your health cover by Rs. 50 Lakh']),
               body, '+05:30', ra, ['marketing', 'sample_price'])


@ins_neg('neg_bank_term_crosssell', 2)
def n_bank_term(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

You're pre-approved for a life cover of Rs. 1 Crore!

As a valued HDFC Bank customer, you can get HDFC Life Click 2 Protect Supreme term insurance at Rs. {r.choice([490, 545, 612])}/month* without any medical tests.

Apply in 3 minutes on NetBanking > Insure.

*Indicative premium for a 30 year old non-smoker male, policy term 30 years. HDFC Bank Ltd. is a corporate agent of HDFC Life (CA0010). Insurance is the subject matter of solicitation. Participation by the bank's customers is purely voluntary.
"""
    return neg('neg_bank_term_crosssell', 'IN', 'HDFC Bank <offers@hdfcbank.net>',
               'Pre-approved: Rs. 1 Crore life cover for your family', body,
               '+05:30', ra, ['marketing', 'bancassurance'])


@ins_neg('neg_not_held_travel', 2)
def n_travel_offer(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    body = f"""
Hi {first(nm)},

Winter holidays coming up? Don't forget travel insurance.

Compare plans from 15 UAE insurers starting at AED {r.choice([19, 25, 29])} for a 7 day trip:
- Schengen visa approved cover
- COVID-19 cover included
- Instant policy by email

Get covered: policybazaar.ae/travel

Policybazaar.ae. Unsubscribe | Privacy policy
"""
    return neg('neg_not_held_travel', 'AE', 'Policybazaar.ae <offers@policybazaar.ae>',
               'Travelling this winter? Get covered from AED 19', body, '+04:00',
               ra, ['marketing', 'not_held'])


@ins_neg('neg_not_held_bike', 1)
def n_bike_offer(r):
    rd, ra = recv(r)
    body = f"""
Your bike deserves better!

Two-wheeler insurance from Rs. {r.choice([457, 482, 514])}* with ACKO.
Zero paperwork. Instant policy. Claims in 3 days.

Buy now: acko.com/bike

*Third party premium for bikes up to 75cc. ACKO General Insurance Limited. IRDAI Reg. No. 157.
"""
    return neg('neg_not_held_bike', 'IN', 'ACKO <offers@acko.com>',
               'Bike insurance from Rs. 457', body, '+05:30', ra,
               ['marketing', 'not_held'])


@ins_neg('neg_pet_ad', 1)
def n_pet(r):
    rd, ra = recv(r)
    body = f"""
Pawsome news!

Protect your furry friend with Bajaj General Pet Dog Insurance. Covers surgery, hospitalisation and third party liability. Plans from Rs. {r.choice([1150, 1299, 1499])} per year.

bajajgeneral.in/pet

Bajaj General Insurance Limited. {IRDAI_FOOT}
"""
    return neg('neg_pet_ad', 'IN', 'Bajaj General Insurance <promotions@bajajgeneral.in>',
               'Insurance for your dog, from Rs. 1,150 a year', body, '+05:30',
               ra, ['marketing'])


@ins_neg('neg_otp', 2)
def n_otp(r):
    rd, ra = recv(r)
    ins = r.choice(['ICICI Lombard', 'Star Health', 'Niva Bupa', 'SBI Life', 'Tata AIG'])
    otp = digits(r, 6)
    body = f"""
{otp} is your OTP to {r.choice(['log in to your account', 'complete your policy purchase', 'verify your mobile number'])} with {ins}. It is valid for 10 minutes. Do not share it with anyone. {ins} never asks for your OTP over a call.
"""
    return neg('neg_otp', 'IN', f'{ins} <noreply@{ins.lower().replace(" ", "")}.com>',
               f'OTP for {ins}', body, '+05:30', ra, ['otp'])


@ins_neg('neg_loan_emi', 2)
def n_loan_emi(r):
    rd, ra = recv(r)
    nm = name(r)
    emi = amt(r, 9000, 32000, paise=False)
    due = rd + days(r.randint(2, 8))
    body = f"""
Dear {nm},

EMI reminder for your car loan

Loan account   : {mask_mid(digits(r, 12))}
EMI amount     : Rs. {inr(emi)}
EMI due date   : {f_slash(due)}

Please keep sufficient balance in your account. Also make sure your vehicle insurance is valid at all times and that the bank's hypothecation is endorsed on it, as required under your loan agreement.

Axis Bank Ltd.
"""
    return neg('neg_loan_emi', 'IN', 'Axis Bank <alerts@axisbank.com>',
               'EMI due reminder', body, '+05:30', ra, ['loan', 'mentions_insurance'])


@ins_neg('neg_card_statement', 2)
def n_card_stmt(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    lines = [(rd - days(r.randint(3, 25)), m, amt(r, 20, 900)) for m in
             ['CARREFOUR MOE', 'ENOC 1023', 'NOON.COM', 'TALABAT']]
    ins_amt = amt(r, 800, 3800)
    lines.append((rd - days(r.randint(3, 25)), r.choice(['ORIENT INSURANCE DUBAI', 'SUKOON INSURANCE ONLINE', 'GIG GULF HEALTH']), ins_amt))
    r.shuffle(lines)
    tot = sum(x[2] for x in lines)
    rows = '\n'.join(f'{f_slash(d)}  {m:<28} AED {wes(a):>10}' for d, m, a in lines)
    body = f"""
Dear {nm},

Your Mashreq Cashback Credit Card statement is ready.

Card number     : XXXX XXXX XXXX {digits(r, 4)}
Statement date  : {f_slash(rd)}
Payment due date: {f_slash(rd + days(25))}

Transactions
{rows}

Total amount due : AED {wes(tot)}
Minimum amount due : AED {wes(max(10000, tot // 20))}

Mashreq Bank PSC
"""
    return neg('neg_card_statement', 'AE', 'Mashreq <estatement@mashreq.com>',
               'Your credit card statement', body, '+04:00', ra,
               ['statement', 'insurer_merchant'])


@ins_neg('neg_newsletter', 2)
def n_newsletter(r):
    rd, ra = recv(r)
    body = f"""
The Wellness Digest | December {rd.year}

1. 5 winter foods that boost immunity
2. How to read your health insurance policy wordings in 10 minutes
3. Myth buster: Do you lose your No Claim Bonus if you make a small claim?
4. Plan spotlight: Optima Secure now with 2X cover from day one, premiums from Rs. {r.choice([11, 13, 15])},{digits(r, 3)} a year for a family of four*

*Indicative premium, Mumbai, 35/33/8/5 years, Rs. 10 Lakh sum insured.

HDFC ERGO General Insurance Company Limited. You are receiving this because you subscribed to our newsletter. Unsubscribe.
"""
    return neg('neg_newsletter', 'IN', 'HDFC ERGO <newsletter@hdfcergo.com>',
               'The Wellness Digest - December edition', body, '+05:30', ra,
               ['newsletter', 'sample_price'])


@ins_neg('neg_travel_quote', 2)
def n_travel_quote(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    st = rd + days(r.randint(10, 40))
    q = f'Q-{digits(r, 7)}'
    p1, p2, p3 = amt(r, 60, 120), amt(r, 120, 220), amt(r, 220, 380)
    body = f"""
Dear {nm},

Thank you for your interest. Here is your travel insurance quote.

Quote reference : {q}
Trip            : Dubai to {r.choice(['Italy', 'France', 'Georgia', 'Turkey', 'United Kingdom'])}
Travel dates    : {f_slash(st)} to {f_slash(st + days(r.randint(5, 14)))}
Travellers      : {r.randint(1, 4)}

Plan        Medical cover     Premium (incl. VAT)
Basic       EUR 30,000        AED {wes(p1)}
Plus        USD 100,000       AED {wes(p2)}
Premier     USD 500,000       AED {wes(p3)}

This quote is valid for 7 days. No cover is in place until you buy the policy and receive your certificate.

InsuranceMarket.ae (Al Ghaith Insurance Brokers)
"""
    return neg('neg_travel_quote', 'AE', 'InsuranceMarket.ae <quotes@insurancemarket.ae>',
               f'Your travel insurance quote {q}', body, '+04:00', ra,
               ['quote', 'travel'])


@ins_neg('neg_motor_quote', 2)
def n_motor_quote(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Hi {first(nm)},

Here are the car insurance quotes you requested for your {r.choice(CARS_IN)}.

Insurer            Plan                      Premium
ICICI Lombard      Comprehensive + Zero Dep  Rs. {inr(amt(r, 9000, 16000))}
Tata AIG           Comprehensive             Rs. {inr(amt(r, 8000, 15000))}
Digit              Comprehensive + RSA       Rs. {inr(amt(r, 7000, 14000))}

Prices are valid for 24 hours. Complete your purchase to get covered.

InsuranceDekho (Girnar Insurance Brokers Pvt. Ltd.), IRDAI Licence No. 588.
"""
    return neg('neg_motor_quote', 'IN', 'InsuranceDekho <quotes@insurancedekho.com>',
               'Your car insurance quotes are ready', body, '+05:30', ra,
               ['quote', 'motor'])


@ins_neg('neg_abandoned_purchase', 2)
def n_abandoned(r):
    rd, ra = recv(r)
    nm = name(r)
    p = amt(r, 14000, 32000)
    body = f"""
Hi {first(nm)},

You were just one step away!

Your health insurance plan (Care Supreme, Rs. 10 Lakh cover, 2 adults) is waiting. Complete your payment of Rs. {inr(p)} to get covered today.

Resume: careinsurance.com/resume/{digits(r, 8)}

This link expires in 48 hours. No cover starts until payment is made and the policy is issued.

Care Health Insurance Limited
"""
    return neg('neg_abandoned_purchase', 'IN', 'Care Health Insurance <buy@careinsurance.com>',
               'Complete your purchase', body, '+05:30', ra,
               ['payment_link', 'abandoned'])


@ins_neg('neg_proposal_medical', 2)
def n_proposal_medical(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

Thank you for applying for Max Life Smart Term Plan Plus. Your proposal no. {digits(r, 9)} is under review.

As part of underwriting, a medical examination has been scheduled:
Date  : {f_mon(rd + days(r.randint(2, 6)))}
Time  : {r.choice(['7:30 AM', '8:00 AM', '8:30 AM'])} (fasting)
Centre: {r.choice(['Thyrocare, Andheri West', 'Metropolis, Kalyani Nagar', 'SRL Diagnostics, Indiranagar'])}

Your policy will be issued after the underwriting decision.

Axis Max Life Insurance Limited
"""
    return neg('neg_proposal_medical', 'IN', 'Axis Max Life <underwriting@axismaxlife.com>',
               'Medical examination scheduled for your proposal', body,
               '+05:30', ra, ['proposal_pending'])


@ins_neg('neg_policy_loan_offer', 2)
def n_policy_loan(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 9)
    body = f"""
Dear {nm},

Need funds? You are eligible for a loan of up to Rs. {inr(amt(r, 50000, 400000, paise=False))} against your policy no. {pol} at {r.choice(['9.0', '9.5', '10.0'])}% p.a. interest.

No credit check. Money in your account in 3 working days. Apply through the customer portal.

Life Insurance Corporation of India
"""
    return neg('neg_policy_loan_offer', 'IN', 'LIC of India <loans@licindia.com>',
               'Loan against your policy', body, '+05:30', ra,
               ['held_policy', 'loan'])


@ins_neg('neg_bonus_declaration', 2)
def n_bonus(r):
    rd, ra = recv(r)
    nm = name(r)
    pol = digits(r, 8)
    body = f"""
Dear {nm},

Bonus declaration for the financial year {rd.year - 1}-{rd.year % 100}

We are pleased to inform you that a reversionary bonus of Rs. {r.choice([38, 42, 45, 48])} per Rs. 1,000 sum assured has been declared for your participating policy no. {pol}.

Accrued bonus to date : Rs. {inr(amt(r, 30000, 250000, paise=False))}

Bonuses are payable on maturity or death as per policy terms.

SBI Life Insurance Company Limited
"""
    return neg('neg_bonus_declaration', 'IN', 'SBI Life <bonus@sbilife.co.in>',
               'Bonus declared on your policy', body, '+05:30', ra,
               ['held_policy', 'bonus'])


@ins_neg('neg_nominee_update', 2)
def n_nominee(r):
    rd, ra = recv(r, tz=r.choice(['+05:30', '+04:00']))
    nm = name(r)
    pol = digits(r, 10)
    body = f"""
Dear {nm},

Service request {digits(r, 9)} completed

As requested, the nominee under policy {pol} has been updated to {r.choice(['Anitha', 'Rekha', 'Arun', 'Suresh'])} ({r.choice(['Spouse', 'Mother', 'Father'])}).

If you did not raise this request, please call us immediately.

Tata AIA Life Insurance Company Limited
"""
    return neg('neg_nominee_update', 'IN', 'Tata AIA Life <servicerequest@tataaia.com>',
               'Your service request is completed', body, '+05:30', ra,
               ['service_request'])


@ins_neg('neg_mandate', 1)
def n_mandate(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

Your e-NACH mandate (UMRN {r.choice(['HDFC', 'ICIC', 'UTIB'])}{digits(r, 16)}) for policy {digits(r, 8)} has been registered successfully. Future premiums up to Rs. {inr(amt(r, 30000, 200000, paise=False))} will be debited automatically on the due date.

ICICI Prudential Life Insurance Company Limited
"""
    return neg('neg_mandate', 'IN', 'ICICI Prudential Life <autopay@iciciprulife.com>',
               'Auto debit registered', body, '+05:30', ra,
               ['service_request', 'mandate'])


@ins_neg('neg_hospital_bill', 2)
def n_hospital_bill(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    tot = amt(r, 2000, 24000)
    pay = int(round(tot * .2))
    body = f"""
Dear {nm},

Thank you for choosing {r.choice(HOSP_AE)}. Please find your final invoice attached.

Invoice number : INV-{digits(r, 8)}
Visit date     : {f_slash(rd - days(r.randint(0, 4)))}
Payer          : {r.choice(['NEXtCARE / GIG Gulf', 'MedNet / Sukoon', 'NAS / Orient Insurance', 'Daman'])}
Total charges  : AED {wes(tot)}
Patient share (co-pay) : AED {wes(pay)}

Payment received with thanks.

Patient Accounts
"""
    return neg('neg_hospital_bill', 'AE', 'Patient Accounts <billing@mediclinic.ae>',
               'Your invoice', body, '+04:00', ra, ['hospital_bill', 'names_insurer'])


@ins_neg('neg_rta_mulkiya', 2)
def n_rta(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    body = f"""
Dear {nm},

Your vehicle registration (Mulkiya) for plate {reg_ae(r)} expires on {f_slash(rd + days(r.randint(10, 30)))}.

To renew:
1. Make sure the vehicle has valid insurance for at least 13 months
2. Pass the technical inspection (if the vehicle is older than 3 years)
3. Pay any outstanding fines

Renew through the RTA Dubai app.

Roads and Transport Authority, Dubai
"""
    return neg('neg_rta_mulkiya', 'AE', 'RTA Dubai <noreply@rta.ae>',
               'Vehicle registration renewal reminder', body, '+04:00', ra,
               ['vehicle_admin', 'mentions_insurance'])


@ins_neg('neg_vfs_travel', 2)
def n_vfs(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    body = f"""
Dear {nm},

Your appointment is confirmed.

Reference: {r.choice(['DXB', 'AUH'])}/{digits(r, 8)}
Visa type: Schengen short stay (tourism)
Date and time: {f_long(rd + days(r.randint(5, 20)))}, {r.choice(['09:15', '10:30', '13:45'])}
Centre: {r.choice(['Wafi Mall, Dubai', 'Al Wahda Mall, Abu Dhabi'])}

Please bring your passport, photographs, bank statements and a travel medical insurance certificate with minimum cover of EUR 30,000 valid in all Schengen states.

VFS Global
"""
    return neg('neg_vfs_travel', 'AE', 'VFS Global <info@vfsglobal.com>',
               'Appointment confirmation', body, '+04:00', ra,
               ['travel', 'mentions_insurance'])


@ins_neg('neg_extended_warranty', 2)
def n_warranty(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    body = f"""
Dear {nm},

Thank you for shopping at Sharaf DG. Your Extended Warranty (2 years) for {r.choice(['Samsung 65" QLED TV', 'Apple MacBook Air 13"', 'LG washing machine 9kg'])} is now active.

Certificate no.: EW{digits(r, 9)}
Amount paid: AED {wes(amt(r, 149, 699))}
Valid till: {f_slash(add_months(rd, 36))}

Sharaf DG
"""
    return neg('neg_extended_warranty', 'AE', 'Sharaf DG <care@sharafdg.com>',
               'Your extended warranty certificate', body, '+04:00', ra,
               ['warranty'])


@ins_neg('neg_rental_cdw', 2)
def n_rental(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    days_ = r.randint(2, 6)
    rate = amt(r, 90, 220)
    cdw = amt(r, 25, 60)
    tot = days_ * (rate + cdw)
    body = f"""
Dear {nm},

Thank you for renting with us. Your final rental agreement is attached.

Agreement no.: RA{digits(r, 8)}
Car: {r.choice(['Nissan Sunny', 'Toyota Yaris', 'Kia Pegas'])}
Rental: {days_} days x AED {wes(rate)}
Super Collision Damage Waiver (insurance): {days_} days x AED {wes(cdw)}
Total charged: AED {wes(tot)}

Thrifty Car Rental UAE
"""
    return neg('neg_rental_cdw', 'AE', 'Thrifty UAE <receipts@thriftyuae.com>',
               'Your rental receipt', body, '+04:00', ra, ['rental'])


@ins_neg('neg_ulip_statement', 2)
def n_ulip(r):
    rd, ra = recv(r)
    nm = name(r)
    units = r.randint(1500, 9000) + r.randint(0, 9999) / 10000
    nav = r.randint(30, 90) + r.randint(0, 9999) / 10000
    body = f"""
Dear {nm},

Your unit statement as on {f_slash(rd - days(r.randint(1, 5)))}

Policy number : {digits(r, 9)}
Fund          : {r.choice(['Equity Top 250 Fund', 'Balanced Opportunities Fund', 'Discovery Fund'])}
Units held    : {units:.4f}
NAV           : {nav:.4f}
Fund value    : Rs. {inr(int(units * nav * 100))}

ICICI Prudential Life Insurance Company Limited
"""
    return neg('neg_ulip_statement', 'IN', 'ICICI Prudential Life <statements@iciciprulife.com>',
               'Your unit statement', body, '+05:30', ra, ['statement', 'ulip'])


@ins_neg('neg_wellness', 2)
def n_wellness(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Hi {first(nm)},

Your free annual health check-up is ready to book!

As a policyholder you get a complimentary health check-up every policy year. Book a slot at any of our partner labs before {f_mon(rd + days(60))}.

Steps this week: {r.randint(18000, 62000)} | Active days: {r.randint(2, 7)}/7

Aditya Birla Health Insurance - Activ Health app
"""
    return neg('neg_wellness', 'IN', 'Activ Health <wellness@adityabirlacapital.com>',
               'Book your free health check-up', body, '+05:30', ra, ['wellness'])


@ins_neg('neg_webinar', 1)
def n_webinar(r):
    rd, ra = recv(r)
    body = f"""
You're invited: "Retirement planning with annuities" - a live webinar

Date: {f_long(rd + days(r.randint(4, 14)))}, 7:00 PM IST
Speaker: {r.choice(['Head of Products', 'Chief Investment Officer'])}, Bajaj Life

Learn how guaranteed income plans fit into your retirement and get your questions answered.

Register: bajajlife.com/webinar
"""
    return neg('neg_webinar', 'IN', 'Bajaj Life <events@bajajlife.com>',
               'Webinar invite: retirement planning', body, '+05:30', ra, ['event'])


@ins_neg('neg_recruit', 1)
def n_recruit(r):
    rd, ra = recv(r, tz='+04:00')
    body = f"""
New job matching your profile

Relationship Manager - Bancassurance (Life and Medical)
Company: A leading UAE insurer
Location: Dubai
Salary: AED 14,000 - 18,000 per month plus incentives

Apply now on Bayt.com
"""
    return neg('neg_recruit', 'AE', 'Bayt.com <jobs@bayt.com>',
               'Job alert: Relationship Manager - Bancassurance', body, '+04:00',
               ra, ['recruit'])


@ins_neg('neg_agent_greeting', 1)
def n_agent(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm} ji,

Wishing you and your family a very Happy New Year {rd.year + 1}! May the year bring good health and prosperity.

For any help with your LIC policies, premium payments or new plans for your children's future, I am always a call away.

{r.choice(['Ramesh Kumar', 'Sudha Nair', 'Prakash Patil'])}
LIC Agent, Chairman's Club Member
Mob: 98{digits(r, 8)}
"""
    return neg('neg_agent_greeting', 'IN', f'LIC Agent <agent{digits(r, 4)}@gmail.com>',
               'Happy New Year!', body, '+05:30', ra, ['greeting'])


@ins_neg('neg_tax_80d_ad', 2)
def n_tax_ad(r):
    rd, ra = recv(r)
    body = f"""
Save up to Rs. 75,000* in taxes under Section 80D

Buy health insurance for yourself and your parents before 31 March and claim deductions while staying protected.

Plans from Rs. {r.choice([18, 21, 24])}/day.

*For self, spouse, children and senior citizen parents, as per prevailing tax laws. Tax benefits are subject to change.

Star Health and Allied Insurance Co. Ltd. Unsubscribe.
"""
    return neg('neg_tax_80d_ad', 'IN', 'Star Health <offers@starhealth.in>',
               'Save tax and stay protected', body, '+05:30', ra,
               ['marketing', 'tax_ad'])


@ins_neg('neg_regulator', 2)
def n_regulator(r):
    rd, ra = recv(r)
    body = f"""
Bima Bharosa - Integrated Grievance Management System

Did you know? If your insurer does not resolve your complaint within 14 days, you can escalate it on bimabharosa.irdai.gov.in or approach the Insurance Ombudsman free of cost.

Beware of spurious calls offering bonus or policy refunds. IRDAI does not sell insurance or announce bonuses.

Issued in public interest by the Insurance Regulatory and Development Authority of India.
"""
    return neg('neg_regulator', 'IN', 'IRDAI <awareness@irdai.gov.in>',
               'Know your rights as a policyholder', body, '+05:30', ra,
               ['regulator'])


@ins_neg('neg_group_enrolment', 2)
def n_group_enrol(r):
    rd, ra = recv(r, tz=r.choice(['+04:00', '+05:30']))
    nm = name(r)
    body = f"""
Hi {first(nm)},

Annual benefits enrolment is open until {f_long(rd + days(r.randint(5, 14)))}.

Please log in to the benefits portal to:
- Add or remove dependants under the group medical insurance
- Choose a top-up (optional, payroll deduction)
- Update your nominee for the group term life cover

If you take no action, your current choices will roll over.

People Team
"""
    return neg('neg_group_enrolment', 'AE', 'People Team <benefits@company-hr.com>',
               'Action required: benefits enrolment', body, '+04:00', ra,
               ['group_enrolment'])


@ins_neg('neg_claim_survey', 2)
def n_survey(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Hi {first(nm)},

Your recent claim ({digits(r, 9)}) was closed. How did we do?

On a scale of 0 to 10, how likely are you to recommend us to a friend?

[0] [1] [2] [3] [4] [5] [6] [7] [8] [9] [10]

It takes less than a minute.

Go Digit General Insurance Ltd.
"""
    return neg('neg_claim_survey', 'IN', 'Digit <feedback@godigit.com>',
               'How was your claim experience?', body, '+05:30', ra, ['survey'])


@ins_neg('neg_network_change', 2)
def n_network(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    body = f"""
Dear Member,

Please note that {r.choice(['Al Zahra Hospital Sharjah', 'Medcare Hospital Al Safa', 'Emirates Hospital Jumeirah'])} will no longer be part of your plan's direct billing network from {f_long(rd + days(r.randint(10, 30)))}. You can continue treatment there on a reimbursement basis.

For the updated provider list, visit the member portal.

NEXtCARE
"""
    return neg('neg_network_change', 'AE', 'NEXtCARE <network@nextcarehealth.com>',
               'Network update', body, '+04:00', ra, ['network'])


@ins_neg('neg_dha_info', 1)
def n_dha(r):
    rd, ra = recv(r, tz='+04:00')
    body = """
Health insurance is mandatory for all residents of Dubai. Employers must provide health insurance for their employees, and sponsors for their dependants. Fines apply for every month without cover.

Check your insurance status in the DHA app.

Dubai Health Authority
"""
    return neg('neg_dha_info', 'AE', 'Dubai Health Authority <info@dha.gov.ae>',
               'Is your health insurance valid?', body, '+04:00', ra,
               ['regulator', 'uae'])


@ins_neg('neg_insurer_dividend', 2)
def n_dividend(r):
    rd, ra = recv(r)
    nm = name(r)
    sh = r.randint(20, 400)
    dps = r.choice([5.5, 6.0, 9.0, 2.5])
    body = f"""
Dear Shareholder,

{nm}

Interim dividend for FY {rd.year}-{(rd.year + 1) % 100}

Company      : {r.choice(['ICICI Lombard General Insurance Company Limited', 'HDFC Life Insurance Company Limited', 'Star Health and Allied Insurance Co. Ltd.'])}
Folio / DP ID: IN30{digits(r, 4)}{digits(r, 8)}
Shares held  : {sh}
Dividend     : Rs. {dps:.2f} per share
Gross amount : Rs. {inr(int(sh * dps * 100))}
TDS          : Rs. {inr(int(sh * dps * 10))}

KFin Technologies Limited, Registrar and Share Transfer Agent
"""
    return neg('neg_insurer_dividend', 'IN', 'KFintech <einward.ris@kfintech.com>',
               'Dividend credit intimation', body, '+05:30', ra,
               ['dividend', 'names_insurer'])


@ins_neg('neg_bank_statement', 2)
def n_bank_stmt(r):
    rd, ra = recv(r)
    nm = name(r)
    rows = []
    bal = amt(r, 40000, 200000)
    for m in ['UPI/SWIGGY', 'NEFT SALARY', 'ACH D-LIC OF INDIA', 'ATM WDL', 'BIL/ONL/STAR HEALTH']:
        a = amt(r, 300, 40000)
        rows.append(f'{f_slash(rd - days(r.randint(1, 28)))}  {m:<24} {inr(a):>12}')
    body = f"""
Dear {nm},

Your account statement for {MONTHS[(rd.month - 2) % 12]} {rd.year} is attached (password protected).

Account: XXXXXXXX{digits(r, 4)}
Closing balance: Rs. {inr(bal)}

Recent transactions
{chr(10).join(rows)}

Kotak Mahindra Bank Ltd.
"""
    return neg('neg_bank_statement', 'IN', 'Kotak Mahindra Bank <statements@kotak.com>',
               'Your monthly account statement', body, '+05:30', ra,
               ['statement', 'insurer_merchant'])


@ins_neg('neg_mf_sip', 2)
def n_sip(r):
    rd, ra = recv(r)
    nm = name(r)
    a = r.choice([2000, 5000, 10000, 15000])
    body = f"""
Dear {nm},

Your SIP instalment of Rs. {inr(a * 100)} in HDFC Flexi Cap Fund - Direct Growth has been processed on {f_slash(rd)}.

Folio: {digits(r, 8)}/{digits(r, 2)}
Units allotted: {a / r.uniform(1500, 2100):.3f}
NAV: {r.uniform(1500, 2100):.4f}

HDFC Mutual Fund. Mutual fund investments are subject to market risks, read all scheme related documents carefully.
"""
    return neg('neg_mf_sip', 'IN', 'HDFC Mutual Fund <service@hdfcfund.com>',
               'SIP processed', body, '+05:30', ra, ['investment'])


@ins_neg('neg_courier', 1)
def n_courier(r):
    rd, ra = recv(r, tz='+04:00')
    body = f"""
Your shipment AWB {digits(r, 10)} has been booked.

From: Dubai, UAE  To: Kochi, India
Weight: {r.randint(2, 18)} kg
Shipping charges: AED {wes(amt(r, 80, 400))}
Shipment insurance (declared value AED {r.randint(5, 40) * 100}): AED {wes(amt(r, 10, 60))}

Aramex
"""
    return neg('neg_courier', 'AE', 'Aramex <noreply@aramex.com>',
               'Shipment booked', body, '+04:00', ra, ['shipping_insurance'])


@ins_neg('neg_card_benefits', 2)
def n_card_benefits(r):
    rd, ra = recv(r)
    body = f"""
Important update to your card benefits

From {f_long(rd + days(30))}, the complimentary air accident cover on your Regalia Gold credit card will be Rs. 1 Crore (earlier Rs. 3 Crore), and the lost card liability cover will be up to Rs. 9 Lakh. Overseas hospitalisation cover of USD 50,000 continues.

Insurance covers are provided by the bank's group insurer and are subject to terms.

HDFC Bank Credit Cards
"""
    return neg('neg_card_benefits', 'IN', 'HDFC Bank <cards@hdfcbank.net>',
               'Changes to your card benefits', body, '+05:30', ra,
               ['card_benefits'])


@ins_neg('neg_flight_booking', 2)
def n_flight(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    body = f"""
Booking confirmed - PNR {''.join(r.choice('ABCDEFGHJKLMNPQRSTUVWXYZ') for _ in range(6))}

Passenger: {nm.upper()}
{r.choice(['DXB - COK', 'DXB - BOM', 'AUH - BLR'])}  {f_mon_sp(rd + days(r.randint(10, 40)))}
Fare paid: AED {wes(amt(r, 650, 2400))}
Travel insurance: Not added (add for AED 39 in Manage booking)

flydubai
"""
    return neg('neg_flight_booking', 'AE', 'flydubai <noreply@flydubai.com>',
               'Your booking is confirmed', body, '+04:00', ra,
               ['travel', 'mentions_insurance'])


@ins_neg('neg_device_protection', 1)
def n_device(r):
    rd, ra = recv(r)
    body = f"""
Your OneAssist Mobile Protection Plan is active

Device: {r.choice(['iPhone 16', 'Samsung Galaxy S25', 'OnePlus 13'])}
Plan: Screen + liquid damage, 12 months
Amount: Rs. {inr(amt(r, 1999, 5999, paise=False))}
Membership ID: OA{digits(r, 9)}

OneAssist Consumer Solutions Pvt. Ltd.
"""
    return neg('neg_device_protection', 'IN', 'OneAssist <care@oneassist.in>',
               'Membership activated', body, '+05:30', ra, ['device_protection'])


@ins_neg('neg_term_quote_ready', 2)
def n_term_quote(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Hi {first(nm)},

Your term insurance quotes are ready

Cover: Rs. {r.choice(['1 Crore', '1.5 Crore', '2 Crore'])} till age {r.choice([60, 65, 70])}
Best price: Rs. {inr(amt(r, 9000, 22000, paise=False))}/year with {r.choice(['Bajaj Life', 'HDFC Life', 'Tata AIA', 'Axis Max Life'])}

Compare 15+ insurers and buy online in 10 minutes. Talk to an advisor: 1800 208 8787.

Policybazaar
"""
    return neg('neg_term_quote_ready', 'IN', 'Policybazaar <term@policybazaar.com>',
               'Your term insurance quotes are ready', body, '+05:30', ra,
               ['quote', 'not_held'])


# ==========================================================================
# FD ADVICES
# ==========================================================================

DEP_POS = []


def dep_pos(source, n=1):
    def deco(f):
        DEP_POS.append((source, f, n))
        return f
    return deco


def mat_q(p, bps, d0, d1):
    """Quarterly compounded maturity value (Indian banks), in minor units."""
    t = (d1 - d0).days / 365.0
    return int(round(p * (1 + bps / 40000.0) ** (4 * t)))


def mat_s(p, bps, d0, d1):
    """Simple interest at maturity (UAE banks, short deposits)."""
    return p + int(round(p * bps / 10000.0 * (d1 - d0).days / 365.0))


def rate_s(bps):
    return f'{bps / 100:.2f}'


def pick_rate(r, lo, hi, step=5):
    return r.randrange(lo, hi + 1, step)


def tenure_in(r):
    return r.choice([(12, '1 Year'), (15, '15 Months'), (24, '2 Years'), (36, '3 Years'),
                     (18, '18 Months'), (6, '6 Months'), (13, '13 Months')])


def dexp(kind, bank, aliases, cur, country, p=None, bps=None, st=None,
         mt=None, ma=None, l4=None, alt=None):
    e = dict(kind=kind, bank=bank, bank_aliases=aliases, currency=cur)
    if country:
        e['country'] = country
    if p is not None:
        e['principal_minor'] = p
    if bps is not None:
        e['rate_bps'] = bps
    if st is not None:
        e['start_on'] = iso(st)
    if mt is not None:
        e['matures_on'] = iso(mt)
    if ma is not None:
        e['maturity_amount_minor'] = ma
    if l4 is not None:
        e['last4'] = l4
    if alt:
        e['kind_alt'] = alt
    return e


DICGC = ('Deposits are insured by DICGC up to Rs. 5 lakh per depositor per '
         'bank, covering principal and interest.')

# ------------------------------------------------------------------- opened


@dep_pos('opened', 1)
def op_sbi_etdr(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 11)
    p = amt(r, 25000, 500000, paise=False, step=1000)
    bps = pick_rate(r, 625, 705)
    mo, ten = tenure_in(r)
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm.upper()},

Your e-TDR / e-STDR has been opened successfully through SBI Online.

Deposit Account No. : {mask_mid(acc)}
Type                : e-STDR (cumulative)
Amount              : INR {inr(p)}
Date of Deposit     : {f_slash(rd)}
Period              : {ten}
Rate of Interest    : {rate_s(bps)}% p.a.
Maturity Date       : {f_slash(mt)}
Maturity Value      : INR {inr(ma)}
Debit Account       : {mask_mid(digits(r, 11))}

The e-receipt can be downloaded from e-Services > e-TDR/e-STDR receipt.

State Bank of India. {DICGC}
"""
    return case('opened', 'IN', 'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
                'e-TDR/e-STDR opened successfully', body, '+05:30', ra,
                ['psu', 'cumulative', 'masked'],
                dexp('opened', 'State Bank of India', ['sbi', 'state bank of india'], 'INR', 'IN',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('opened', 1)
def op_hdfc_booking(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '50300' + digits(r, 9)
    p = amt(r, 50000, 1000000, paise=False, step=5000)
    bps = pick_rate(r, 640, 740)
    mo, ten = tenure_in(r)
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Thank you for booking a Fixed Deposit with HDFC Bank.

| Fixed Deposit number | {fd} |
| Deposit amount       | Rs. {inr(p)} |
| Value date           | {f_mon_sp(rd)} |
| Tenure               | {ten} |
| Interest rate        | {rate_s(bps)}% p.a. |
| Interest payout      | Reinvestment (on maturity) |
| Maturity date        | {f_mon_sp(mt)} |
| Maturity amount      | Rs. {inr(ma)} |
| Maturity instruction | Auto renew principal and interest |

Your FD advice is attached.

Warm regards,
HDFC Bank Limited
"""
    return case('opened', 'IN', 'HDFC Bank <alerts@hdfcbank.net>',
                'Fixed Deposit booked successfully', body, '+05:30', ra,
                ['private', 'pipe_table'],
                dexp('opened', 'HDFC Bank Limited', ['hdfc bank', 'hdfc'], 'INR', 'IN',
                     p, bps, rd, mt, ma, fd[-4:]))


@dep_pos('opened', 1)
def op_icici_imobile(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 12)
    p = amt(r, 10000, 300000, paise=False, step=1000)
    bps = pick_rate(r, 650, 725)
    dd = r.choice([390, 444, 455, 500, 730])
    mt = rd + days(dd)
    body = f"""
Dear {nm},

Your Fixed Deposit has been opened via iMobile.

FD number         : XXXXXXXX{fd[-4:]}
Amount            : INR {inr(p)}
Interest rate     : {rate_s(bps)}% p.a.
Tenure            : {dd} days
Opening date      : {f_mon(rd)}
Maturity date     : {f_mon(mt)}

Interest will be compounded quarterly and paid at maturity.

ICICI Bank Limited
"""
    return case('opened', 'IN', 'ICICI Bank <customercare@icicibank.com>',
                'Fixed Deposit opened', body, '+05:30', ra,
                ['private', 'days_tenure'],
                dexp('opened', 'ICICI Bank Limited', ['icici bank', 'icici'], 'INR', 'IN',
                     p, bps, rd, mt, None, fd[-4:]))


@dep_pos('opened', 1)
def op_axis_senior(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '92' + digits(r, 13)
    p = amt(r, 100000, 1500000, paise=False, step=10000)
    base = pick_rate(r, 660, 720)
    eff = base + 50
    mo, ten = tenure_in(r)
    mt = add_months(rd, mo)
    ma = mat_q(p, eff, rd, mt)
    body = f"""
Dear {nm},

Your Fixed Deposit is now active.

Deposit number   : {fd}
Principal        : Rs. {inr(p)}
Deposit date     : {f_dash(rd)}
Tenure           : {ten}
Card rate        : {rate_s(base)}% p.a.
Senior citizen additional rate : 0.50% p.a.
Effective rate of interest     : {rate_s(eff)}% p.a.
Maturity date    : {f_dash(mt)}
Maturity amount  : Rs. {inr(ma)}

Axis Bank Ltd. {DICGC}
"""
    return case('opened', 'IN', 'Axis Bank <alerts@axisbank.com>',
                'Your Fixed Deposit is active', body, '+05:30', ra,
                ['private', 'senior_citizen'],
                dexp('opened', 'Axis Bank Ltd.', ['axis bank', 'axis'], 'INR', 'IN',
                     p, eff, rd, mt, ma, fd[-4:]))


@dep_pos('opened', 1)
def op_kotak_811(r):
    rd, ra = recv(r)
    fd = digits(r, 10)
    p = amt(r, 5000, 200000, paise=False, step=500)
    bps = pick_rate(r, 600, 740)
    dd = r.choice([180, 270, 365, 390, 400])
    mt = rd + days(dd)
    body = f"""
Your Kotak FD of Rs.{inr(p, False)} (FD No. xx{fd[-4:]}) is booked @ {rate_s(bps)}% p.a. for {dd} days. Maturity on {f_mon2(mt)}. -Kotak Mahindra Bank
"""
    return case('opened', 'IN', 'Kotak Mahindra Bank <alerts@kotak.com>',
                'FD booked', body, '+05:30', ra,
                ['private', 'sms_style', 'two_digit_year'],
                dexp('opened', 'Kotak Mahindra Bank', ['kotak'], 'INR', 'IN',
                     p, bps, None, mt, None, fd[-4:]))


@dep_pos('opened', 1)
def op_idfc_monthly(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '10' + digits(r, 9)
    p = amt(r, 100000, 1000000, paise=False, step=25000)
    bps = pick_rate(r, 675, 775)
    mo, ten = r.choice([(12, '1 year'), (24, '2 years'), (36, '3 years')])
    mt = add_months(rd, mo)
    body = f"""
Dear {nm},

Fixed Deposit confirmation

Deposit account number : {fd}
Deposit amount         : INR {inr(p)}
Interest rate          : {rate_s(bps)}% p.a.
Interest payout        : Monthly (credited to your savings account)
Start date             : {f_long(rd)}
Maturity date          : {f_long(mt)}
Maturity amount        : INR {inr(p)}

IDFC FIRST Bank Limited
"""
    return case('opened', 'IN', 'IDFC FIRST Bank <noreply@idfcfirstbank.com>',
                'Your FD is confirmed', body, '+05:30', ra,
                ['private', 'monthly_payout'],
                dexp('opened', 'IDFC FIRST Bank Limited', ['idfc first', 'idfc'], 'INR', 'IN',
                     p, bps, rd, mt, p, fd[-4:]))


@dep_pos('opened', 2)
def op_stablemoney_sfb(r):
    rd, ra = recv(r)
    nm = name(r)
    bank = r.choice([('Suryoday Small Finance Bank', ['suryoday']),
                     ('Shivalik Small Finance Bank', ['shivalik']),
                     ('Unity Small Finance Bank', ['unity']),
                     ('Utkarsh Small Finance Bank', ['utkarsh'])])
    fd = digits(r, 14)
    p = amt(r, 10000, 400000, paise=False, step=1000)
    bps = pick_rate(r, 790, 905)
    mo = r.choice([12, 18, 24, 30])
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Hi {first(nm)},

Your FD is booked!

Bank            : {bank[0]}
FD number       : {fd}
Amount invested : Rs. {inr(p)}
Interest rate   : {rate_s(bps)}% p.a.
Booked on       : {f_ord(rd)}
Matures on      : {f_ord(mt)}
Maturity amount : Rs. {inr(ma)}

Your FD is held directly with {bank[0]} and is insured by DICGC up to Rs. 5 Lakh. Stable Money is a technology platform and does not hold your money.

Team Stable Money
"""
    return case('opened', 'IN', 'Stable Money <fd@stablemoney.in>',
                f'Your {bank[0]} FD is booked', body, '+05:30', ra,
                ['sfb', 'aggregator', 'ordinal_dates'],
                dexp('opened', bank[0], bank[1], 'INR', 'IN', p, bps, rd, mt, ma, fd[-4:]))


@dep_pos('opened', 1)
def op_bajaj_finance(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 12)
    p = amt(r, 15000, 500000, paise=False, step=1000)
    bps = pick_rate(r, 725, 860)
    mo = r.choice([12, 24, 33, 36, 44])
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Thank you for investing in Bajaj Finance Fixed Deposit. Your Fixed Deposit Receipt (FDR) is attached.

FDR number       : {fd}
Deposit amount   : Rs. {inr(p)}
Scheme           : Cumulative
Tenor            : {mo} months
Rate of interest : {rate_s(bps)}% p.a.
Date of deposit  : {f_slash(rd)}
Maturity date    : {f_slash(mt)}
Maturity amount  : Rs. {inr(ma)}

Bajaj Finance Limited is rated CRISIL AAA/Stable and [ICRA]AAA(Stable). Deposits with NBFCs are not insured by DICGC.
CIN: L65910MH1987PLC042961.
"""
    return case('opened', 'IN', 'Bajaj Finance <fd.services@bajajfinserv.in>',
                'Your Bajaj Finance FD receipt', body, '+05:30', ra,
                ['nbfc', 'corporate_fd'],
                dexp('opened', 'Bajaj Finance Limited', ['bajaj finance', 'bajaj finserv'], 'INR', 'IN',
                     p, bps, rd, mt, ma, fd[-4:]))


@dep_pos('opened', 1)
def op_shriram_finance(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = f'{r.choice(["CHN", "PNE", "HYD", "KCH"])}{digits(r, 8)}'
    p = amt(r, 50000, 500000, paise=False, step=5000)
    bps = pick_rate(r, 790, 915)
    mo = r.choice([12, 24, 36, 50, 60])
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Greetings from Shriram Finance!

We acknowledge your deposit and thank you for your trust.

Deposit No.      : {fd}
Amount           : Rs. {inr(p)}
Period           : {mo} months
ROI              : {rate_s(bps)}% (cumulative)
Deposit Date     : {f_dot(rd)}
Due Date         : {f_dot(mt)}
Maturity Value   : Rs. {inr(ma)}

The deposit certificate will be sent to your registered address.

Shriram Finance Limited, Sri Towers, Plot No. 14A, South Phase, Industrial Estate, Guindy, Chennai 600032.
"""
    return case('opened', 'IN', 'Shriram Finance <deposits@shriramfinance.in>',
                'Deposit acknowledgement', body, '+05:30', ra,
                ['nbfc', 'corporate_fd', 'dot_dates', 'alnum_number'],
                dexp('opened', 'Shriram Finance Limited', ['shriram finance', 'shriram'], 'INR', 'IN',
                     p, bps, rd, mt, ma, last4(fd)))


@dep_pos('opened', 1)
def op_pnb_housing(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 10)
    p = amt(r, 25000, 400000, paise=False, step=5000)
    bps = pick_rate(r, 720, 790)
    mo = r.choice([12, 24, 36, 60])
    mt = add_months(rd, mo)
    body = f"""
Dear {nm},

Your fixed deposit with PNB Housing Finance has been booked.

Deposit number: {fd}
Amount: Rs. {inr(p)}
Interest rate: {rate_s(bps)}% p.a.
Deposit date: {f_long(rd)}
Maturity date: {f_long(mt)}

PNB Housing Finance Limited is registered with the National Housing Bank. Public deposits are not insured.
"""
    return case('opened', 'IN', 'PNB Housing Finance <deposits@pnbhousing.com>',
                'Fixed deposit booked', body, '+05:30', ra,
                ['hfc', 'corporate_fd'],
                dexp('opened', 'PNB Housing Finance Limited', ['pnb housing'], 'INR', 'IN',
                     p, bps, rd, mt, None, fd[-4:]))


@dep_pos('opened', 1)
def op_bob_psu(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 14)
    p = amt(r, 10000, 500000, paise=False, step=1000)
    bps = pick_rate(r, 625, 715)
    dd = r.choice([400, 444, 555, 365, 730])
    mt = rd + days(dd)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
BANK OF BARODA
TERM DEPOSIT ADVICE

Dear Customer,

A term deposit has been opened as per details below:

A/c No.        : {acc}
Name           : {nm.upper()}
Principal      : Rs. {inr(p)}
Period         : {dd} days
ROI            : {rate_s(bps)} %
Open Date      : {f_dash(rd)}
Maturity Date  : {f_dash(mt)}
Maturity Amt   : Rs. {inr(ma)}

This is a system generated advice.
Bank of Baroda
"""
    return case('opened', 'IN', 'Bank of Baroda <alerts@bankofbaroda.com>',
                'Term Deposit Advice', body, '+05:30', ra,
                ['psu', 'all_caps'],
                dexp('opened', 'Bank of Baroda', ['bank of baroda', 'bob'], 'INR', 'IN',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('opened', 1)
def op_canara_kamadhenu(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 13)
    p = amt(r, 20000, 600000, paise=False, step=1000)
    bps = pick_rate(r, 625, 725)
    mo, ten = tenure_in(r)
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Your Kamadhenu Deposit (cumulative term deposit) has been opened.

Deposit A/c No: {acc}
Deposit Amount: Rs.{inr(p)}
Rate of Interest: {rate_s(bps)}%
Date of Deposit: {f_slash(rd)}
Due Date: {f_slash(mt)}
Due Amount: Rs.{inr(ma)}

Canara Bank
"""
    return case('opened', 'IN', 'Canara Bank <canarabank@canarabank.com>',
                'Deposit opened', body, '+05:30', ra,
                ['psu', 'due_date_word'],
                dexp('opened', 'Canara Bank', ['canara'], 'INR', 'IN',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('opened', 1)
def op_union_bank(r):
    rd, ra = recv(r)
    acc = digits(r, 15)
    p = amt(r, 10000, 300000, paise=False, step=1000)
    bps = pick_rate(r, 640, 730)
    dd = r.choice([333, 456, 999, 365])
    mt = rd + days(dd)
    body = f"""
Dear Customer, FD A/c {mask_mid(acc)} opened for Rs.{inr(p)} on {f_dash(rd)} @ {rate_s(bps)}% for {dd} days, maturity {f_dash(mt)}. -Union Bank of India
"""
    return case('opened', 'IN', 'Union Bank of India <alerts@unionbankofindia.bank.in>',
                'FD opened', body, '+05:30', ra,
                ['psu', 'sms_style'],
                dexp('opened', 'Union Bank of India', ['union bank'], 'INR', 'IN',
                     p, bps, rd, mt, None, acc[-4:]))


@dep_pos('opened', 1)
def op_au_sfb(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 16)
    p = amt(r, 10000, 500000, paise=False, step=1000)
    bps = pick_rate(r, 700, 810)
    mo = r.choice([12, 18, 24])
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Hi {first(nm)},

Your AU Fixed Deposit is booked.

FD account: {fd}
Amount: Rs. {inr(p)}
Rate: {rate_s(bps)}% p.a.
Tenure: {mo} months
From {f_mon(rd)} to {f_mon(mt)}
Maturity value: Rs. {inr(ma)}

AU Small Finance Bank Limited. {DICGC}
"""
    return case('opened', 'IN', 'AU Small Finance Bank <alerts@aubank.in>',
                'FD booked', body, '+05:30', ra,
                ['sfb', 'from_to'],
                dexp('opened', 'AU Small Finance Bank Limited', ['au small finance', 'au bank'], 'INR', 'IN',
                     p, bps, rd, mt, ma, fd[-4:]))


@dep_pos('opened', 1)
def op_equitas_taxsaver(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 12)
    p = r.choice([50000, 100000, 150000]) * 100
    bps = pick_rate(r, 700, 725)
    mt = add_months(rd, 60)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Your Tax Saver Fixed Deposit has been opened. This deposit has a lock-in period of 5 years and qualifies for deduction under Section 80C.

Deposit number : {fd}
Amount         : Rs. {inr(p)}
Interest rate  : {rate_s(bps)}% p.a.
Opened on      : {f_slash(rd)}
Matures on     : {f_slash(mt)}
Maturity amount: Rs. {inr(ma)}

Premature withdrawal is not allowed.

Equitas Small Finance Bank Limited
"""
    return case('opened', 'IN', 'Equitas Small Finance Bank <alerts@equitasbank.com>',
                'Tax Saver FD opened', body, '+05:30', ra,
                ['sfb', 'tax_saver', 'lock_in'],
                dexp('opened', 'Equitas Small Finance Bank Limited', ['equitas'], 'INR', 'IN',
                     p, bps, rd, mt, ma, fd[-4:]))


@dep_pos('opened', 1)
def op_saraswat_coop(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 15)
    p = amt(r, 25000, 500000, paise=False, step=5000)
    bps = pick_rate(r, 700, 775)
    mo = r.choice([12, 15, 24, 36])
    mt = add_months(rd, mo)
    body = f"""
Dear {nm},

Term deposit receipt generated.

Deposit A/c : {acc}
Amount      : Rs. {inr(p)}
ROI         : {rate_s(bps)}% p.a.
Value Date  : {f_dash(rd)}
Maturity    : {f_dash(mt)}

Saraswat Co-operative Bank Ltd. (Scheduled Bank). {DICGC}
"""
    return case('opened', 'IN', 'Saraswat Bank <alerts@saraswatbank.com>',
                'Term deposit receipt', body, '+05:30', ra,
                ['coop'],
                dexp('opened', 'Saraswat Co-operative Bank Ltd.', ['saraswat'], 'INR', 'IN',
                     p, bps, rd, mt, None, acc[-4:]))


@dep_pos('opened', 1)
def op_enbd_fd(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = '1' + digits(r, 12)
    p = amt(r, 10000, 500000, paise=False, step=5000)
    bps = pick_rate(r, 300, 450)
    mo = r.choice([3, 6, 12])
    mt = add_months(rd, mo)
    ma = mat_s(p, bps, rd, mt)
    body = f"""
Dear {nm},

Your Fixed Deposit has been opened successfully.

Deposit account number : {mask_mid(acc)}
Deposit amount         : AED {wes(p)}
Interest rate          : {rate_s(bps)}% p.a.
Start date             : {f_mon_sp(rd)}
Maturity date          : {f_mon_sp(mt)}
Amount at maturity     : AED {wes(ma)}
On maturity            : Credit principal and interest to account {mask_mid(digits(r, 12))}

Emirates NBD Bank PJSC is licensed by the Central Bank of the UAE.
"""
    return case('opened', 'AE', 'Emirates NBD <noreply@emiratesnbd.com>',
                'Fixed Deposit confirmation', body, '+04:00', ra,
                ['uae', 'conventional'],
                dexp('opened', 'Emirates NBD Bank PJSC', ['emirates nbd', 'enbd'], 'AED', 'AE',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('opened', 1)
def op_fab_td(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    td = f'TD{digits(r, 10)}'
    p = amt(r, 25000, 1000000, paise=False, step=5000)
    bps = pick_rate(r, 310, 440)
    mo = r.choice([1, 3, 6, 12])
    mt = add_months(rd, mo)
    body = f"""
Dear {nm},

Thank you for placing a Term Deposit with First Abu Dhabi Bank.

Deposit reference : {td}
Currency / Amount : AED {wes(p)}
Profit/interest rate : {rate_s(bps)}% per annum
Value date        : {f_slash(rd)}
Maturity date     : {f_slash(mt)}
Tenor             : {mo} month(s)

First Abu Dhabi Bank PJSC, regulated by the Central Bank of the UAE.
"""
    return case('opened', 'AE', 'FAB <customerservice@bankfab.com>',
                'Term Deposit placed', body, '+04:00', ra,
                ['uae', 'conventional', 'alnum_number'],
                dexp('opened', 'First Abu Dhabi Bank PJSC', ['fab', 'first abu dhabi'], 'AED', 'AE',
                     p, bps, rd, mt, None, last4(td)))


@dep_pos('opened', 1)
def op_adcb_usd(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 13)
    p = amt(r, 5000, 200000, paise=False, step=1000)
    bps = pick_rate(r, 350, 470)
    mo = r.choice([3, 6, 12])
    mt = add_months(rd, mo)
    ma = mat_s(p, bps, rd, mt)
    body = f"""
Dear {nm},

Your fixed deposit is confirmed.

Account number   : ****{acc[-4:]}
Currency         : USD
Principal        : {wes(p)}
Rate             : {rate_s(bps)}%
Booking date     : {f_long(rd)}
Maturity date    : {f_long(mt)}
Maturity amount  : {wes(ma)}

Abu Dhabi Commercial Bank PJSC
"""
    return case('opened', 'AE', 'ADCB <adcbalerts@adcb.com>',
                'Fixed deposit confirmation', body, '+04:00', ra,
                ['uae', 'usd'],
                dexp('opened', 'Abu Dhabi Commercial Bank PJSC', ['adcb', 'abu dhabi commercial bank'], 'USD', 'AE',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('opened', 1)
def op_mashreq_neo(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 12)
    p = amt(r, 5000, 300000, paise=False, step=1000)
    bps = pick_rate(r, 325, 480)
    mo = r.choice([3, 6, 12])
    mt = add_months(rd, mo)
    body = f"""
Hi {first(nm)},

Your Mashreq Neo Fixed Deposit is live.

FD number: {acc}
Amount: AED {wes(p, False)}
Rate: {rate_s(bps)}% p.a.
Opened: {f_usshort(rd)}
Matures: {f_usshort(mt)}

Mashreq Bank PSC
"""
    return case('opened', 'AE', 'Mashreq Neo <neo@mashreq.com>',
                'Your Fixed Deposit is live', body, '+04:00', ra,
                ['uae', 'digital'],
                dexp('opened', 'Mashreq Bank PSC', ['mashreq'], 'AED', 'AE',
                     p, bps, rd, mt, None, acc[-4:]))


@dep_pos('opened', 1)
def op_dib_wakala(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    ref = digits(r, 15)
    p = amt(r, 10000, 500000, paise=False, step=5000)
    bps = pick_rate(r, 300, 430)
    mo = r.choice([3, 6, 12])
    mt = add_months(rd, mo)
    body = f"""
Dear {nm},

Your Wakala Investment Deposit has been booked.

Deposit number          : {ref}
Investment amount       : AED {wes(p)}
Expected profit rate    : {rate_s(bps)}% p.a.
Wakala fee              : As per the Wakala agreement
Investment date         : {f_slash(rd)}
Maturity date           : {f_slash(mt)}

The expected profit is not guaranteed and is subject to the actual performance of the investment.

Dubai Islamic Bank PJSC
"""
    return case('opened', 'AE', 'Dubai Islamic Bank <noreply@dib.ae>',
                'Wakala deposit confirmation', body, '+04:00', ra,
                ['uae', 'islamic', 'expected_profit'],
                dexp('opened', 'Dubai Islamic Bank PJSC', ['dubai islamic', 'dib'], 'AED', 'AE',
                     p, bps, rd, mt, None, ref[-4:]))


@dep_pos('opened', 1)
def op_adib_mudaraba(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 11)
    p = amt(r, 10000, 400000, paise=False, step=5000)
    bps = pick_rate(r, 280, 410)
    mo = r.choice([6, 12])
    mt = add_months(rd, mo)
    body = f"""
Dear {nm},

Thank you for opening a Term Investment Deposit (Mudaraba) with ADIB.

Account number            : XXXXXXX{acc[-4:]}
Amount                    : AED {wes(p)}
Anticipated profit rate   : {rate_s(bps)}% p.a.
Start date                : {f_mon(rd)}
Maturity date             : {f_mon(mt)}

Profit is distributed based on the actual results of the Mudaraba pool.

Abu Dhabi Islamic Bank PJSC
"""
    return case('opened', 'AE', 'ADIB <customerservice@adib.ae>',
                'Term Investment Deposit opened', body, '+04:00', ra,
                ['uae', 'islamic', 'anticipated_profit'],
                dexp('opened', 'Abu Dhabi Islamic Bank PJSC', ['adib', 'abu dhabi islamic'], 'AED', 'AE',
                     p, bps, rd, mt, None, acc[-4:]))


@dep_pos('opened', 1)
def op_rakbank(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 13)
    p = amt(r, 10000, 250000, paise=False, step=1000)
    bps = pick_rate(r, 330, 470)
    mo = r.choice([3, 6, 9, 12])
    mt = add_months(rd, mo)
    ma = mat_s(p, bps, rd, mt)
    body = f"""
Dear {nm},

Fixed Deposit Advice

Your fixed deposit no. {acc} of AED {wes(p)} has been placed on {f_dash(rd)} at {rate_s(bps)}% p.a. for {mo} months. It will mature on {f_dash(mt)} with a maturity value of AED {wes(ma)}.

RAKBANK (The National Bank of Ras Al Khaimah (P.S.C.))
"""
    return case('opened', 'AE', 'RAKBANK <alerts@rakbank.ae>',
                'Fixed Deposit Advice', body, '+04:00', ra,
                ['uae', 'prose'],
                dexp('opened', 'The National Bank of Ras Al Khaimah (P.S.C.)', ['rakbank', 'ras al khaimah'], 'AED', 'AE',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('opened', 1)
def op_wio_fixed_space(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    ref = digits(r, 10)
    p = amt(r, 3000, 150000, paise=False, step=500)
    bps = pick_rate(r, 350, 510)
    mo = r.choice([3, 6, 12])
    mt = add_months(rd, mo)
    body = f"""
Hi {first(nm)},

Your Fixed Saving Space is set up.

Space ID: {ref}
Amount locked: AED {wes(p)}
Interest: {rate_s(bps)}% p.a., paid at maturity
Start: {f_mon_sp(rd)}
Maturity: {f_mon_sp(mt)}

Wio Bank PJSC, licensed by the Central Bank of the UAE.
"""
    return case('opened', 'AE', 'Wio Bank <hello@wio.io>',
                'Your Fixed Saving Space is ready', body, '+04:00', ra,
                ['uae', 'digital', 'fixed_space'],
                dexp('opened', 'Wio Bank PJSC', ['wio'], 'AED', 'AE',
                     p, bps, rd, mt, None, ref[-4:]))


@dep_pos('opened', 1)
def op_hsbc_uae_td(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = f'{digits(r, 3)}-{digits(r, 6)}-{digits(r, 3)}'
    p = amt(r, 20000, 500000, paise=False, step=5000)
    bps = pick_rate(r, 300, 420)
    mo = r.choice([1, 3, 6])
    mt = add_months(rd, mo)
    body = f"""
Dear {nm},

Time deposit confirmation

Account number : {acc}
Currency       : AED
Amount         : {wes(p)}
Interest rate  : {rate_s(bps)}% p.a.
Start date     : {f_slash(rd)}
Maturity date  : {f_slash(mt)}

HSBC Bank Middle East Limited, UAE Branch, P.O. Box 66, Dubai, United Arab Emirates. Regulated by the Central Bank of the UAE.
"""
    return case('opened', 'AE', 'HSBC UAE <noreply@hsbc.ae>',
                'Time deposit confirmation', body, '+04:00', ra,
                ['uae', 'global_bank', 'says_uae'],
                dexp('opened', 'HSBC Bank Middle East Limited', ['hsbc'], 'AED', 'AE',
                     p, bps, rd, mt, None, last4(acc)))


@dep_pos('opened', 1)
def op_federal_nre_aed(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r)
    acc = digits(r, 14)
    p = amt(r, 100000, 2000000, paise=False, step=1000)
    aed_m = int(round(p / 23.5))
    bps = pick_rate(r, 640, 730)
    mo = r.choice([12, 15, 24])
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Your NRE Fixed Deposit has been opened. Funds received by remittance of AED {wes(aed_m)} from the UAE were converted and deposited.

NRE FD account no. : {acc}
Deposit amount     : INR {inr(p)}
Rate of interest   : {rate_s(bps)}% p.a. (tax free in India)
Date of deposit    : {f_mon(rd)}
Maturity date      : {f_mon(mt)}
Maturity value     : INR {inr(ma)}

Federal Bank Ltd. {DICGC}
"""
    return case('opened', 'IN', 'Federal Bank <nri@federalbank.co.in>',
                'NRE Fixed Deposit opened', body, '+04:00', ra,
                ['nre', 'two_currencies', 'private'],
                dexp('opened', 'Federal Bank Ltd.', ['federal bank', 'federal'], 'INR', 'IN',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('opened', 1)
def op_sbi_fcnr_usd(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r)
    acc = digits(r, 11)
    p = amt(r, 5000, 100000, paise=False, step=500)
    bps = pick_rate(r, 450, 525)
    mt = add_months(rd, r.choice([12, 24, 36]))
    body = f"""
Dear {nm.upper()},

FCNR(B) deposit opened

Account No.   : {mask_mid(acc)}
Currency      : USD
Amount        : USD {wes(p)}
Interest rate : {rate_s(bps)}% p.a.
Date          : {f_slash(rd)}
Maturity date : {f_slash(mt)}

State Bank of India, NRI Branch
"""
    return case('opened', 'IN', 'SBI <nri.alerts@sbi.co.in>',
                'FCNR(B) deposit opened', body, '+04:00', ra,
                ['fcnr', 'usd', 'psu'],
                dexp('opened', 'State Bank of India', ['sbi', 'state bank of india'], 'USD', 'IN',
                     p, bps, rd, mt, None, acc[-4:]))


# ------------------------------------------------------------------ renewed

@dep_pos('renewed', 1)
def rn_hdfc_auto(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '50300' + digits(r, 9)
    old_p = amt(r, 50000, 800000, paise=False, step=5000)
    p = old_p + amt(r, 3000, 60000)
    bps = pick_rate(r, 640, 735)
    mo, ten = tenure_in(r)
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Your Fixed Deposit has been renewed automatically as per your maturity instruction.

Fixed Deposit number : {fd}
Renewal date         : {f_mon_sp(rd)}
Renewed amount (principal + interest) : Rs. {inr(p)}
Tenure               : {ten}
Rate of interest     : {rate_s(bps)}% p.a.
New maturity date    : {f_mon_sp(mt)}
Maturity amount      : Rs. {inr(ma)}

HDFC Bank Limited. {DICGC}
"""
    return case('renewed', 'IN', 'HDFC Bank <alerts@hdfcbank.net>',
                'Your Fixed Deposit has been renewed', body, '+05:30', ra,
                ['private', 'auto_renewed'],
                dexp('renewed', 'HDFC Bank Limited', ['hdfc bank', 'hdfc'], 'INR', 'IN',
                     p, bps, rd, mt, ma, fd[-4:]))


@dep_pos('renewed', 1)
def rn_icici_new_number(r):
    rd, ra = recv(r)
    nm = name(r)
    old = digits(r, 12)
    new = digits(r, 12)
    p = amt(r, 40000, 600000)
    bps = pick_rate(r, 650, 725)
    mt = add_months(rd, r.choice([12, 15, 24]))
    body = f"""
Dear {nm},

FD Renewal Advice

Your FD no. {old} matured on {f_slash(rd)} and has been renewed.

New Deposit No.  : {new}
Principal        : INR {inr(p)}
Rate             : {rate_s(bps)}% p.a.
Effective date   : {f_slash(rd)}
Maturity date    : {f_slash(mt)}

ICICI Bank Limited
"""
    return case('renewed', 'IN', 'ICICI Bank <customercare@icicibank.com>',
                'FD Renewal Advice', body, '+05:30', ra,
                ['private', 'old_new_numbers'],
                dexp('renewed', 'ICICI Bank Limited', ['icici bank', 'icici'], 'INR', 'IN',
                     p, bps, rd, mt, None, new[-4:]))


@dep_pos('renewed', 1)
def rn_sbi_stdr(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 11)
    p = amt(r, 30000, 700000)
    bps = pick_rate(r, 625, 705)
    dd = r.choice([444, 365, 730, 1095])
    mt = rd + days(dd)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear Customer,

Your STDR A/c {mask_mid(acc)} has been auto renewed on {f_dash(rd)} for {dd} days with principal of Rs.{inr(p)} @ {rate_s(bps)}% p.a. Maturity date: {f_dash(mt)}, maturity value Rs.{inr(ma)}.

State Bank of India
"""
    return case('renewed', 'IN', 'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
                'Term deposit auto renewed', body, '+05:30', ra,
                ['psu', 'prose', 'auto_renewed'],
                dexp('renewed', 'State Bank of India', ['sbi', 'state bank of india'], 'INR', 'IN',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('renewed', 1)
def rn_kotak(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 10)
    p = amt(r, 20000, 400000)
    bps = pick_rate(r, 600, 740)
    mt = rd + days(r.choice([390, 365, 180]))
    body = f"""
Dear {nm},

Your FD xx{fd[-4:]} has been renewed.

Renewed principal: Rs. {inr(p)}
Interest rate: {rate_s(bps)}% p.a.
Renewed on: {f_mon(rd)}
Maturity: {f_mon(mt)}

Kotak Mahindra Bank
"""
    return case('renewed', 'IN', 'Kotak Mahindra Bank <alerts@kotak.com>',
                'FD renewed', body, '+05:30', ra,
                ['private', 'masked'],
                dexp('renewed', 'Kotak Mahindra Bank', ['kotak'], 'INR', 'IN',
                     p, bps, rd, mt, None, fd[-4:]))


@dep_pos('renewed', 1)
def rn_boi_principal_only(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 15)
    p = amt(r, 25000, 500000, paise=False, step=5000)
    bps = pick_rate(r, 625, 725)
    mt = add_months(rd, r.choice([12, 24]))
    body = f"""
BANK OF INDIA

Dear {nm.upper()},

Your term deposit A/c {acc} has been renewed for the principal amount of Rs. {inr(p)} only. The interest of the previous period has been credited to your savings account.

Renewal date : {f_slash(rd)}
ROI          : {rate_s(bps)}%
Due date     : {f_slash(mt)}

Bank of India
"""
    return case('renewed', 'IN', 'Bank of India <boi.alerts@bankofindia.co.in>',
                'Term deposit renewed', body, '+05:30', ra,
                ['psu', 'principal_only'],
                dexp('renewed', 'Bank of India', ['bank of india', 'boi'], 'INR', 'IN',
                     p, bps, rd, mt, None, acc[-4:]))


@dep_pos('renewed', 1)
def rn_enbd_rollover(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = '1' + digits(r, 12)
    p = amt(r, 10000, 400000)
    bps = pick_rate(r, 290, 440)
    mo = r.choice([3, 6, 12])
    mt = add_months(rd, mo)
    body = f"""
Dear {nm},

Your Fixed Deposit has been renewed.

Deposit account     : {mask_mid(acc)}
Renewed amount      : AED {wes(p)}
New interest rate   : {rate_s(bps)}% p.a.
Renewal date        : {f_mon_sp(rd)}
New maturity date   : {f_mon_sp(mt)}

Emirates NBD Bank PJSC
"""
    return case('renewed', 'AE', 'Emirates NBD <noreply@emiratesnbd.com>',
                'Fixed Deposit renewed', body, '+04:00', ra,
                ['uae', 'auto_renewed'],
                dexp('renewed', 'Emirates NBD Bank PJSC', ['emirates nbd', 'enbd'], 'AED', 'AE',
                     p, bps, rd, mt, None, acc[-4:]))


@dep_pos('renewed', 1)
def rn_adcb_rolled_no_start(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 13)
    p = amt(r, 10000, 300000)
    bps = pick_rate(r, 310, 450)
    old_mt = rd - days(r.randint(0, 2))
    mt = add_months(old_mt, r.choice([3, 6]))
    body = f"""
Dear {nm},

Your fixed deposit ****{acc[-4:]} matured on {f_long(old_mt)} and has been rolled over for a further term.

Amount rolled over : AED {wes(p)}
Rate               : {rate_s(bps)}%
Next maturity date : {f_long(mt)}

Abu Dhabi Commercial Bank PJSC
"""
    return case('renewed', 'AE', 'ADCB <adcbalerts@adcb.com>',
                'Fixed deposit rolled over', body, '+04:00', ra,
                ['uae', 'rollover', 'no_start_printed'],
                dexp('renewed', 'Abu Dhabi Commercial Bank PJSC', ['adcb', 'abu dhabi commercial bank'], 'AED', 'AE',
                     p, bps, None, mt, None, acc[-4:]))


@dep_pos('renewed', 1)
def rn_mashreq(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 12)
    p = amt(r, 20000, 500000)
    bps = pick_rate(r, 320, 470)
    mt = add_months(rd, r.choice([3, 6, 12]))
    ma = mat_s(p, bps, rd, mt)
    body = f"""
Dear {nm},

Fixed Deposit renewal confirmation

Deposit number : {acc}
Principal      : AED {wes(p)}
Interest rate  : {rate_s(bps)}%
Value date     : {f_slash(rd)}
Maturity date  : {f_slash(mt)}
Interest at maturity : AED {wes(ma - p)}
Total at maturity    : AED {wes(ma)}

Mashreq Bank PSC
"""
    return case('renewed', 'AE', 'Mashreq <alerts@mashreq.com>',
                'Fixed Deposit renewal confirmation', body, '+04:00', ra,
                ['uae', 'interest_and_total'],
                dexp('renewed', 'Mashreq Bank PSC', ['mashreq'], 'AED', 'AE',
                     p, bps, rd, mt, ma, acc[-4:]))


@dep_pos('renewed', 1)
def rn_dib_islamic(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    ref = digits(r, 15)
    p = amt(r, 10000, 400000)
    bps = pick_rate(r, 290, 420)
    mt = add_months(rd, r.choice([3, 6, 12]))
    body = f"""
Dear {nm},

Your Wakala Investment Deposit {ref} has been renewed on {f_slash(rd)}.

Renewed investment amount : AED {wes(p)}
Expected profit rate      : {rate_s(bps)}% p.a.
New maturity date         : {f_slash(mt)}

Dubai Islamic Bank PJSC
"""
    return case('renewed', 'AE', 'Dubai Islamic Bank <noreply@dib.ae>',
                'Wakala deposit renewed', body, '+04:00', ra,
                ['uae', 'islamic', 'expected_profit'],
                dexp('renewed', 'Dubai Islamic Bank PJSC', ['dubai islamic', 'dib'], 'AED', 'AE',
                     p, bps, rd, mt, None, ref[-4:]))


@dep_pos('renewed', 1)
def rn_indusind(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '2' + digits(r, 11)
    p = amt(r, 25000, 400000)
    bps = pick_rate(r, 700, 785)
    mt = add_months(rd, r.choice([12, 18, 24]))
    body = f"""
Dear {nm},

Your IndusInd Bank Fixed Deposit {fd} has been renewed with effect from {f_dash(rd)}.

Amount: Rs. {inr(p)}
Interest: {rate_s(bps)}% p.a.
Maturity: {f_dash(mt)}

IndusInd Bank Ltd.
"""
    return case('renewed', 'IN', 'IndusInd Bank <transactionalert@indusind.com>',
                'FD renewed', body, '+05:30', ra,
                ['private'],
                dexp('renewed', 'IndusInd Bank Ltd.', ['indusind'], 'INR', 'IN',
                     p, bps, rd, mt, None, fd[-4:]))


@dep_pos('renewed', 1)
def rn_bajaj_finance(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 12)
    p = amt(r, 25000, 500000)
    bps = pick_rate(r, 725, 860)
    mo = r.choice([12, 24, 36])
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Your Bajaj Finance Fixed Deposit has been renewed. Your renewed Fixed Deposit Receipt is attached.

FDR number       : {fd}
Renewal amount   : Rs. {inr(p)}
Tenor            : {mo} months
Rate of interest : {rate_s(bps)}% p.a.
Renewal date     : {f_slash(rd)}
Maturity date    : {f_slash(mt)}
Maturity amount  : Rs. {inr(ma)}

Bajaj Finance Limited
"""
    return case('renewed', 'IN', 'Bajaj Finance <fd.services@bajajfinserv.in>',
                'Your FD has been renewed', body, '+05:30', ra,
                ['nbfc', 'corporate_fd'],
                dexp('renewed', 'Bajaj Finance Limited', ['bajaj finance', 'bajaj finserv'], 'INR', 'IN',
                     p, bps, rd, mt, ma, fd[-4:]))


@dep_pos('renewed', 1)
def rn_indian_bank(r):
    rd, ra = recv(r)
    acc = digits(r, 10)
    p = amt(r, 20000, 300000)
    bps = pick_rate(r, 610, 715)
    mt = rd + days(r.choice([400, 444, 555]))
    body = f"""
Dear Customer, your Deposit A/c no. XXXXXX{acc[-4:]} renewed on {f_dash(rd)} for Rs.{inr(p)}, ROI {rate_s(bps)}%, due on {f_dash(mt)}. -Indian Bank
"""
    return case('renewed', 'IN', 'Indian Bank <alerts@indianbank.co.in>',
                'Deposit renewed', body, '+05:30', ra,
                ['psu', 'sms_style'],
                dexp('renewed', 'Indian Bank', ['indian bank'], 'INR', 'IN',
                     p, bps, rd, mt, None, acc[-4:]))


@dep_pos('renewed', 1)
def rn_cbd(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 13)
    p = amt(r, 20000, 300000)
    bps = pick_rate(r, 300, 450)
    mt = add_months(rd, r.choice([3, 6]))
    body = f"""
Dear {nm},

We have renewed your fixed deposit no. {acc} as instructed.

Renewal date: {f_us(rd)}
Amount: AED {wes(p)}
Rate: {rate_s(bps)}% per annum
Maturity: {f_us(mt)}

Commercial Bank of Dubai PSC
"""
    return case('renewed', 'AE', 'CBD <alerts@cbd.ae>',
                'Fixed deposit renewed', body, '+04:00', ra,
                ['uae', 'us_dates'],
                dexp('renewed', 'Commercial Bank of Dubai PSC', ['cbd', 'commercial bank of dubai'], 'AED', 'AE',
                     p, bps, rd, mt, None, acc[-4:]))


@dep_pos('renewed', 1)
def rn_karnataka_bank(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 16)
    p = amt(r, 20000, 400000)
    bps = pick_rate(r, 650, 740)
    mo, ten = tenure_in(r)
    mt = add_months(rd, mo)
    ma = mat_q(p, bps, rd, mt)
    body = f"""
Dear {nm},

Renewal of your term deposit

Deposit account : {acc}
Renewed on      : {f_dot(rd)}
Period          : {ten}
Amount          : Rs. {inr(p)}
Rate            : {rate_s(bps)}%
Maturity date   : {f_dot(mt)}
Maturity value  : Rs. {inr(ma)}

Karnataka Bank Ltd. {DICGC}
"""
    return case('renewed', 'IN', 'Karnataka Bank <alerts@ktkbank.com>',
                'Term deposit renewed', body, '+05:30', ra,
                ['private', 'dot_dates'],
                dexp('renewed', 'Karnataka Bank Ltd.', ['karnataka bank'], 'INR', 'IN',
                     p, bps, rd, mt, ma, acc[-4:]))


# ------------------------------------------------------------------ matured

@dep_pos('matured', 1)
def mt_hdfc_proceeds(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '50300' + digits(r, 9)
    p = amt(r, 50000, 800000, paise=False, step=5000)
    st = add_months(rd, -r.choice([12, 15, 24]))
    bps = pick_rate(r, 650, 760)
    ma = mat_q(p, bps, st, rd)
    tds = int(round((ma - p) * 0.1))
    body = f"""
Dear {nm},

Your Fixed Deposit has matured and the proceeds have been credited to your account.

Fixed Deposit number : {fd}
Principal            : Rs. {inr(p)}
Date of maturity     : {f_mon_sp(rd)}
Gross maturity amount: Rs. {inr(ma)}
TDS deducted         : Rs. {inr(tds)}
Net amount credited  : Rs. {inr(ma - tds)} to account XXXX{digits(r, 4)}

HDFC Bank Limited
"""
    return case('matured', 'IN', 'HDFC Bank <alerts@hdfcbank.net>',
                'Fixed Deposit matured - proceeds credited', body, '+05:30', ra,
                ['private', 'maturity_credit', 'tds'],
                dexp('matured', 'HDFC Bank Limited', ['hdfc bank', 'hdfc'], 'INR', 'IN',
                     p, None, None, rd, ma, fd[-4:]))


@dep_pos('matured', 1)
def mt_sbi(r):
    rd, ra = recv(r)
    acc = digits(r, 11)
    p = amt(r, 20000, 500000, paise=False, step=1000)
    ma = p + amt(r, 1500, 60000)
    body = f"""
Dear Customer, your TDR A/c {mask_mid(acc)} of Rs.{inr(p)} has matured on {f_dash(rd)}. Maturity proceeds of Rs.{inr(ma)} credited to your SB A/c. -SBI
"""
    return case('matured', 'IN', 'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
                'Deposit matured', body, '+05:30', ra,
                ['psu', 'sms_style'],
                dexp('matured', 'State Bank of India', ['sbi', 'state bank of india'], 'INR', 'IN',
                     p, None, None, rd, ma, acc[-4:]))


@dep_pos('matured', 1)
def mt_axis(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '92' + digits(r, 13)
    p = amt(r, 50000, 900000, paise=False, step=10000)
    st = add_months(rd, -r.choice([6, 12, 24]))
    bps = pick_rate(r, 600, 730)
    ma = mat_q(p, bps, st, rd)
    body = f"""
Dear {nm},

Maturity advice

Deposit number     : {fd}
Deposit date       : {f_dash(st)}
Maturity date      : {f_dash(rd)}
Principal amount   : Rs. {inr(p)}
Rate of interest   : {rate_s(bps)}%
Maturity amount    : Rs. {inr(ma)}
Credited to        : Savings account XXXX{digits(r, 4)}

Axis Bank Ltd.
"""
    return case('matured', 'IN', 'Axis Bank <alerts@axisbank.com>',
                'Maturity advice', body, '+05:30', ra,
                ['private', 'full_advice'],
                dexp('matured', 'Axis Bank Ltd.', ['axis bank', 'axis'], 'INR', 'IN',
                     p, bps, st, rd, ma, fd[-4:]))


@dep_pos('matured', 1)
def mt_fab(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    td = f'TD{digits(r, 10)}'
    p = amt(r, 25000, 600000, paise=False, step=5000)
    st = add_months(rd, -r.choice([3, 6]))
    bps = pick_rate(r, 320, 450)
    ma = mat_s(p, bps, st, rd)
    body = f"""
Dear {nm},

Your term deposit {td} matured on {f_slash(rd)}.

Principal      : AED {wes(p)}
Interest       : AED {wes(ma - p)}
Total credited : AED {wes(ma)}

First Abu Dhabi Bank PJSC
"""
    return case('matured', 'AE', 'FAB <customerservice@bankfab.com>',
                'Term deposit matured', body, '+04:00', ra,
                ['uae', 'maturity_credit'],
                dexp('matured', 'First Abu Dhabi Bank PJSC', ['fab', 'first abu dhabi'], 'AED', 'AE',
                     p, None, None, rd, ma, last4(td)))


@dep_pos('matured', 1)
def mt_enbd(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = '1' + digits(r, 12)
    p = amt(r, 10000, 300000, paise=False, step=1000)
    ma = p + amt(r, 80, 9000)
    body = f"""
Dear {nm},

Your Fixed Deposit {mask_mid(acc)} has matured on {f_mon_sp(rd)}. AED {wes(ma)} (principal AED {wes(p)} plus interest) has been credited to your current account.

Emirates NBD Bank PJSC
"""
    return case('matured', 'AE', 'Emirates NBD <noreply@emiratesnbd.com>',
                'Fixed Deposit matured', body, '+04:00', ra,
                ['uae', 'prose'],
                dexp('matured', 'Emirates NBD Bank PJSC', ['emirates nbd', 'enbd'], 'AED', 'AE',
                     p, None, None, rd, ma, acc[-4:]))


@dep_pos('matured', 1)
def mt_adib_actual_profit(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 11)
    p = amt(r, 10000, 300000, paise=False, step=5000)
    prof = amt(r, 120, 8000)
    body = f"""
Dear {nm},

Your Term Investment Deposit (Mudaraba) XXXXXXX{acc[-4:]} has matured on {f_mon(rd)}.

Investment amount : AED {wes(p)}
Actual profit     : AED {wes(prof)}
Total paid        : AED {wes(p + prof)}

Abu Dhabi Islamic Bank PJSC
"""
    return case('matured', 'AE', 'ADIB <customerservice@adib.ae>',
                'Deposit matured', body, '+04:00', ra,
                ['uae', 'islamic', 'actual_profit'],
                dexp('matured', 'Abu Dhabi Islamic Bank PJSC', ['adib', 'abu dhabi islamic'], 'AED', 'AE',
                     p, None, None, rd, p + prof, acc[-4:]))


@dep_pos('matured', 1)
def mt_shriram(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = f'{r.choice(["CHN", "MDU", "BLR"])}{digits(r, 8)}'
    p = amt(r, 50000, 400000, paise=False, step=5000)
    st = add_months(rd, -r.choice([24, 36]))
    bps = pick_rate(r, 780, 900)
    ma = mat_q(p, bps, st, rd)
    body = f"""
Dear {nm},

Your deposit no. {fd} with Shriram Finance matured on {f_dot(rd)}. The maturity value of Rs. {inr(ma)} has been transferred to your bank account by NEFT.

Thank you for investing with us. Reinvest today and earn up to 9.40% p.a.

Shriram Finance Limited
"""
    return case('matured', 'IN', 'Shriram Finance <deposits@shriramfinance.in>',
                'Deposit matured', body, '+05:30', ra,
                ['nbfc', 'corporate_fd', 'upsell_rate'],
                dexp('matured', 'Shriram Finance Limited', ['shriram finance', 'shriram'], 'INR', 'IN',
                     None, None, None, rd, ma, last4(fd)))


@dep_pos('matured', 1)
def mt_pnb(r):
    rd, ra = recv(r)
    acc = digits(r, 16)
    p = amt(r, 20000, 300000, paise=False, step=1000)
    ma = p + amt(r, 1200, 40000)
    body = f"""
PUNJAB NATIONAL BANK

Dear Customer,

Term deposit A/c No. {acc} has matured on {f_slash(rd)}.
Principal: Rs. {inr(p)}
Maturity value: Rs. {inr(ma)}
The proceeds have been credited to your linked account.

Punjab National Bank
"""
    return case('matured', 'IN', 'PNB <pnbalerts@pnb.bank.in>',
                'Term deposit matured', body, '+05:30', ra,
                ['psu'],
                dexp('matured', 'Punjab National Bank', ['punjab national', 'pnb'], 'INR', 'IN',
                     p, None, None, rd, ma, acc[-4:]))


@dep_pos('matured', 1)
def mt_ujjivan(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 14)
    p = amt(r, 10000, 300000, paise=False, step=1000)
    st = add_months(rd, -r.choice([12, 18]))
    bps = pick_rate(r, 725, 825)
    ma = mat_q(p, bps, st, rd)
    body = f"""
Hi {first(nm)},

Your Ujjivan FD {acc} has matured today, {f_long(rd)}.

Amount invested : Rs. {inr(p)}
Interest rate   : {rate_s(bps)}%
Maturity amount : Rs. {inr(ma)}

The amount has been credited to your savings account.

Ujjivan Small Finance Bank Limited
"""
    return case('matured', 'IN', 'Ujjivan Small Finance Bank <alerts@ujjivan.com>',
                'Your FD has matured', body, '+05:30', ra,
                ['sfb'],
                dexp('matured', 'Ujjivan Small Finance Bank Limited', ['ujjivan'], 'INR', 'IN',
                     p, bps, None, rd, ma, acc[-4:]))


@dep_pos('matured', 1)
def mt_cosmos_coop(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 15)
    p = amt(r, 20000, 300000, paise=False, step=5000)
    ma = p + amt(r, 1500, 45000)
    body = f"""
Dear {nm},

Fixed deposit A/c {acc} matured on {f_dash(rd)}. Maturity amount Rs. {inr(ma)} transferred to SB A/c.

The Cosmos Co-operative Bank Ltd.
"""
    return case('matured', 'IN', 'Cosmos Bank <alerts@cosmosbank.in>',
                'Deposit matured', body, '+05:30', ra,
                ['coop', 'short'],
                dexp('matured', 'The Cosmos Co-operative Bank Ltd.', ['cosmos'], 'INR', 'IN',
                     None, None, None, rd, ma, acc[-4:]))


@dep_pos('matured', 1)
def mt_emirates_islamic(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 12)
    p = amt(r, 10000, 250000, paise=False, step=1000)
    prof = amt(r, 100, 6000)
    body = f"""
Dear {nm},

Your Wakala deposit no. {acc} matured on {f_slash(rd)}.

Deposit amount: AED {wes(p)}
Profit paid: AED {wes(prof)}
Amount credited at maturity: AED {wes(p + prof)}

Emirates Islamic Bank PJSC
"""
    return case('matured', 'AE', 'Emirates Islamic <alerts@emiratesislamic.ae>',
                'Wakala deposit matured', body, '+04:00', ra,
                ['uae', 'islamic'],
                dexp('matured', 'Emirates Islamic Bank PJSC', ['emirates islamic'], 'AED', 'AE',
                     p, None, None, rd, p + prof, acc[-4:]))


@dep_pos('matured', 1)
def mt_yes(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 15)
    p = amt(r, 25000, 500000, paise=False, step=5000)
    st = add_months(rd, -12)
    bps = pick_rate(r, 700, 800)
    ma = mat_q(p, bps, st, rd)
    body = f"""
Dear {nm},

Your YES BANK Fixed Deposit {fd} has matured.

Opening date  : {f_mon(st)}
Maturity date : {f_mon(rd)}
Principal     : INR {inr(p)}
Maturity value: INR {inr(ma)}

The maturity proceeds are credited to your account.

YES BANK Limited
"""
    return case('matured', 'IN', 'YES BANK <alerts@yesbank.in>',
                'Fixed Deposit matured', body, '+05:30', ra,
                ['private'],
                dexp('matured', 'YES BANK Limited', ['yes bank'], 'INR', 'IN',
                     p, None, st, rd, ma, fd[-4:]))


@dep_pos('matured', 1)
def mt_nbf(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 12)
    p = amt(r, 20000, 400000, paise=False, step=5000)
    ma = p + amt(r, 150, 9000)
    body = f"""
Dear {nm},

Fixed deposit maturity notification

Deposit no.       : {acc}
Matured on        : {f_long(rd)}
Principal         : AED {wes(p)}
Maturity proceeds : AED {wes(ma)}

National Bank of Fujairah PJSC
"""
    return case('matured', 'AE', 'NBF <alerts@nbf.ae>',
                'Fixed deposit maturity notification', body, '+04:00', ra,
                ['uae'],
                dexp('matured', 'National Bank of Fujairah PJSC', ['nbf', 'national bank of fujairah'], 'AED', 'AE',
                     p, None, None, rd, ma, acc[-4:]))


@dep_pos('matured', 1)
def mt_bajaj_finance(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 12)
    p = amt(r, 25000, 400000, paise=False, step=1000)
    ma = p + amt(r, 3000, 90000)
    body = f"""
Dear {nm},

Your Fixed Deposit {fd} has matured on {f_slash(rd)}. Maturity amount of Rs. {inr(ma)} against a deposit of Rs. {inr(p)} has been credited to your bank account ending {digits(r, 4)}.

Bajaj Finance Limited
"""
    return case('matured', 'IN', 'Bajaj Finance <fd.services@bajajfinserv.in>',
                'FD maturity credited', body, '+05:30', ra,
                ['nbfc', 'prose'],
                dexp('matured', 'Bajaj Finance Limited', ['bajaj finance', 'bajaj finserv'], 'INR', 'IN',
                     p, None, None, rd, ma, fd[-4:]))


# ------------------------------------------------------------------- closed

@dep_pos('closed', 1)
def cl_icici_two_rates(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 12)
    p = amt(r, 30000, 500000, paise=False, step=1000)
    c = pick_rate(r, 680, 740)
    a = c - 100
    st = add_months(rd, -r.randint(3, 10))
    paid = p + amt(r, 500, 15000)
    body = f"""
Dear {nm},

Your Fixed Deposit has been closed before maturity as requested.

FD number              : XXXXXXXX{fd[-4:]}
Deposit date           : {f_mon(st)}
Closure date           : {f_mon(rd)}
Principal              : INR {inr(p)}
Contracted rate        : {rate_s(c)}% p.a.
Applicable rate (after 1% penalty) : {rate_s(a)}% p.a.
Amount paid            : INR {inr(paid)}

ICICI Bank Limited
"""
    return case('closed', 'IN', 'ICICI Bank <customercare@icicibank.com>',
                'FD closed before maturity', body, '+05:30', ra,
                ['private', 'premature', 'two_rates'],
                dexp('closed', 'ICICI Bank Limited', ['icici bank', 'icici'], 'INR', 'IN',
                     p, None, st, None, None, fd[-4:]))


@dep_pos('closed', 1)
def cl_hdfc_one_rate(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '50300' + digits(r, 9)
    p = amt(r, 25000, 600000, paise=False, step=5000)
    c = pick_rate(r, 650, 740)
    body = f"""
Dear {nm},

Your Fixed Deposit {fd} has been prematurely closed on {f_mon_sp(rd)} through NetBanking.

Principal: Rs. {inr(p)}
Rate of interest: {rate_s(c)}% p.a.
Premature closure penalty as per the bank's policy has been applied. The proceeds are credited to your savings account.

HDFC Bank Limited
"""
    return case('closed', 'IN', 'HDFC Bank <alerts@hdfcbank.net>',
                'Fixed Deposit closed', body, '+05:30', ra,
                ['private', 'premature', 'one_rate'],
                dexp('closed', 'HDFC Bank Limited', ['hdfc bank', 'hdfc'], 'INR', 'IN',
                     p, c, None, None, None, fd[-4:]))


@dep_pos('closed', 1)
def cl_sbi_liquidated(r):
    rd, ra = recv(r)
    acc = digits(r, 11)
    p = amt(r, 20000, 400000, paise=False, step=1000)
    body = f"""
Dear Customer, your TDR A/c {mask_mid(acc)} for Rs.{inr(p)} has been closed prematurely on {f_dash(rd)} and proceeds credited to your SB A/c. If not done by you, call 18001234. -SBI
"""
    return case('closed', 'IN', 'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
                'Deposit closed', body, '+05:30', ra,
                ['psu', 'premature', 'sms_style'],
                dexp('closed', 'State Bank of India', ['sbi', 'state bank of india'], 'INR', 'IN',
                     p, None, None, None, None, acc[-4:]))


@dep_pos('closed', 1)
def cl_enbd_break(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = '1' + digits(r, 12)
    p = amt(r, 10000, 300000, paise=False, step=1000)
    body = f"""
Dear {nm},

Your Fixed Deposit {mask_mid(acc)} has been broken before maturity on {f_mon_sp(rd)} as requested.

Principal returned : AED {wes(p)}
Interest paid      : AED 0.00 (no interest is paid on deposits broken before maturity)

Emirates NBD Bank PJSC
"""
    return case('closed', 'AE', 'Emirates NBD <noreply@emiratesnbd.com>',
                'Fixed Deposit closed early', body, '+04:00', ra,
                ['uae', 'premature', 'broken_word'],
                dexp('closed', 'Emirates NBD Bank PJSC', ['emirates nbd', 'enbd'], 'AED', 'AE',
                     p, None, None, None, None, acc[-4:]))


@dep_pos('closed', 1)
def cl_mashreq(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 12)
    p = amt(r, 10000, 250000, paise=False, step=1000)
    pen = amt(r, 20, 600)
    body = f"""
Dear {nm},

Premature withdrawal confirmation

Deposit number   : {acc}
Withdrawal date  : {f_slash(rd)}
Principal        : AED {wes(p)}
Early withdrawal charge : AED {wes(pen)}
Amount credited  : AED {wes(p - pen)}

Mashreq Bank PSC
"""
    return case('closed', 'AE', 'Mashreq <alerts@mashreq.com>',
                'Premature withdrawal confirmation', body, '+04:00', ra,
                ['uae', 'premature', 'penalty'],
                dexp('closed', 'Mashreq Bank PSC', ['mashreq'], 'AED', 'AE',
                     p, None, None, None, None, acc[-4:]))


@dep_pos('closed', 1)
def cl_axis(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '92' + digits(r, 13)
    p = amt(r, 25000, 500000, paise=False, step=5000)
    c = pick_rate(r, 660, 725)
    a = c - 100
    st = add_months(rd, -r.randint(4, 14))
    body = f"""
Dear {nm},

Premature closure of Fixed Deposit {fd}

Opened on: {f_dash(st)}
Closed on: {f_dash(rd)}
Principal: Rs. {inr(p)}
Original rate: {rate_s(c)}% | Rate applied: {rate_s(a)}%

Axis Bank Ltd.
"""
    return case('closed', 'IN', 'Axis Bank <alerts@axisbank.com>',
                'FD closed', body, '+05:30', ra,
                ['private', 'premature', 'two_rates'],
                dexp('closed', 'Axis Bank Ltd.', ['axis bank', 'axis'], 'INR', 'IN',
                     p, None, st, None, None, fd[-4:]))


@dep_pos('closed', 1)
def cl_idfc(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '10' + digits(r, 9)
    p = amt(r, 50000, 500000, paise=False, step=5000)
    body = f"""
Dear {nm},

As requested, your Fixed Deposit {fd} of INR {inr(p)} has been closed on {f_long(rd)}. The closure proceeds have been credited to your savings account. No premature closure charges were applied.

IDFC FIRST Bank Limited
"""
    return case('closed', 'IN', 'IDFC FIRST Bank <noreply@idfcfirstbank.com>',
                'FD closure confirmation', body, '+05:30', ra,
                ['private', 'premature', 'no_penalty'],
                dexp('closed', 'IDFC FIRST Bank Limited', ['idfc first', 'idfc'], 'INR', 'IN',
                     p, None, None, None, None, fd[-4:]))


@dep_pos('closed', 1)
def cl_kotak(r):
    rd, ra = recv(r)
    fd = digits(r, 10)
    p = amt(r, 5000, 200000, paise=False, step=500)
    body = f"""
Your Kotak FD xx{fd[-4:]} of Rs.{inr(p, False)} has been closed prematurely on {f_mon2(rd)}. Amount credited to a/c xx{digits(r, 4)}. -Kotak Mahindra Bank
"""
    return case('closed', 'IN', 'Kotak Mahindra Bank <alerts@kotak.com>',
                'FD closed', body, '+05:30', ra,
                ['private', 'premature', 'sms_style'],
                dexp('closed', 'Kotak Mahindra Bank', ['kotak'], 'INR', 'IN',
                     p, None, None, None, None, fd[-4:]))


@dep_pos('closed', 1)
def cl_adcb(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 13)
    p = amt(r, 10000, 300000, paise=False, step=1000)
    body = f"""
Dear {nm},

Your fixed deposit ****{acc[-4:]} for AED {wes(p)} was closed before maturity on {f_long(rd)}. Funds are available in your account.

Abu Dhabi Commercial Bank PJSC
"""
    return case('closed', 'AE', 'ADCB <adcbalerts@adcb.com>',
                'Fixed deposit closed', body, '+04:00', ra,
                ['uae', 'premature'],
                dexp('closed', 'Abu Dhabi Commercial Bank PJSC', ['adcb', 'abu dhabi commercial bank'], 'AED', 'AE',
                     p, None, None, None, None, acc[-4:]))


@dep_pos('closed', 1)
def cl_canara(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 13)
    p = amt(r, 20000, 300000, paise=False, step=1000)
    c = pick_rate(r, 625, 725)
    st = add_months(rd, -r.randint(3, 12))
    body = f"""
Dear {nm},

Deposit A/c No: {acc}
Date of Deposit: {f_slash(st)}
Deposit Amount: Rs.{inr(p)}
ROI: {rate_s(c)}%
Closed on: {f_slash(rd)} (premature)

Canara Bank
"""
    return case('closed', 'IN', 'Canara Bank <canarabank@canarabank.com>',
                'Deposit closed', body, '+05:30', ra,
                ['psu', 'premature', 'one_rate'],
                dexp('closed', 'Canara Bank', ['canara'], 'INR', 'IN',
                     p, c, st, None, None, acc[-4:]))


@dep_pos('closed', 1)
def cl_equitas(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 12)
    p = amt(r, 10000, 300000, paise=False, step=1000)
    body = f"""
Hi {first(nm)},

Your FD {fd} with Equitas has been closed on {f_dash(rd)} before maturity. Principal of Rs. {inr(p)} and applicable interest have been credited to your account.

Equitas Small Finance Bank Limited
"""
    return case('closed', 'IN', 'Equitas Small Finance Bank <alerts@equitasbank.com>',
                'FD closed', body, '+05:30', ra,
                ['sfb', 'premature'],
                dexp('closed', 'Equitas Small Finance Bank Limited', ['equitas'], 'INR', 'IN',
                     p, None, None, None, None, fd[-4:]))


@dep_pos('closed', 1)
def cl_dib_early(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    ref = digits(r, 15)
    p = amt(r, 10000, 300000, paise=False, step=5000)
    body = f"""
Dear {nm},

Your Wakala Investment Deposit {ref} has been redeemed early on {f_slash(rd)} at your request. Investment amount AED {wes(p)} has been returned to your account. Profit for the period has been adjusted as per the early redemption terms.

Dubai Islamic Bank PJSC
"""
    return case('closed', 'AE', 'Dubai Islamic Bank <noreply@dib.ae>',
                'Early redemption of Wakala deposit', body, '+04:00', ra,
                ['uae', 'islamic', 'premature', 'redeemed_word'],
                dexp('closed', 'Dubai Islamic Bank PJSC', ['dubai islamic', 'dib'], 'AED', 'AE',
                     p, None, None, None, None, ref[-4:]))


# ----------------------------------------------------------- renewal_notice
# Labelled renewed, matured accepted (kind_alt).

@dep_pos('renewal_notice', 1)
def nt_hdfc(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = '50300' + digits(r, 9)
    p = amt(r, 50000, 700000, paise=False, step=5000)
    mt = rd + days(r.randint(5, 20))
    body = f"""
Dear {nm},

Your Fixed Deposit {fd} of Rs. {inr(p)} is maturing on {f_mon_sp(mt)}.

As per your instruction, it will be automatically renewed for the same tenure at the interest rate prevailing on the date of maturity. To change the instruction, visit NetBanking > Deposits before the maturity date.

HDFC Bank Limited
"""
    return case('renewal_notice', 'IN', 'HDFC Bank <alerts@hdfcbank.net>',
                'Your FD is maturing soon', body, '+05:30', ra,
                ['private', 'auto_renewal_notice'],
                dexp('renewed', 'HDFC Bank Limited', ['hdfc bank', 'hdfc'], 'INR', 'IN',
                     p, None, None, mt, None, fd[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_icici_rate(r):
    rd, ra = recv(r)
    nm = name(r)
    fd = digits(r, 12)
    p = amt(r, 30000, 500000)
    mt = rd + days(r.randint(5, 15))
    bps = pick_rate(r, 650, 725)
    body = f"""
Dear {nm},

Your FD XXXXXXXX{fd[-4:]} for INR {inr(p)} matures on {f_slash(mt)} and will be auto-renewed for {r.choice(['1 year', '15 months', '2 years'])}. The current rate for this tenure is {rate_s(bps)}% p.a.

ICICI Bank Limited
"""
    return case('renewal_notice', 'IN', 'ICICI Bank <customercare@icicibank.com>',
                'FD auto renewal intimation', body, '+05:30', ra,
                ['private', 'auto_renewal_notice', 'current_rate'],
                dexp('renewed', 'ICICI Bank Limited', ['icici bank', 'icici'], 'INR', 'IN',
                     p, bps, None, mt, None, fd[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_sbi(r):
    rd, ra = recv(r)
    acc = digits(r, 11)
    mt = rd + days(r.randint(3, 10))
    ma = amt(r, 30000, 600000)
    body = f"""
Dear Customer, your TDR A/c {mask_mid(acc)} will mature on {f_dash(mt)} with maturity value Rs.{inr(ma)} and will be auto renewed as per your instructions. -SBI
"""
    return case('renewal_notice', 'IN', 'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
                'Deposit maturing', body, '+05:30', ra,
                ['psu', 'sms_style', 'auto_renewal_notice'],
                dexp('renewed', 'State Bank of India', ['sbi', 'state bank of india'], 'INR', 'IN',
                     None, None, None, mt, ma, acc[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_enbd(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = '1' + digits(r, 12)
    p = amt(r, 10000, 300000, paise=False, step=1000)
    mt = rd + days(r.randint(4, 14))
    body = f"""
Dear {nm},

Your Fixed Deposit {mask_mid(acc)} of AED {wes(p)} will mature on {f_mon_sp(mt)} and will be renewed automatically for the same period at the rate applicable on that date.

Emirates NBD Bank PJSC
"""
    return case('renewal_notice', 'AE', 'Emirates NBD <noreply@emiratesnbd.com>',
                'Upcoming renewal of your Fixed Deposit', body, '+04:00', ra,
                ['uae', 'auto_renewal_notice'],
                dexp('renewed', 'Emirates NBD Bank PJSC', ['emirates nbd', 'enbd'], 'AED', 'AE',
                     p, None, None, mt, None, acc[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_adcb(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 13)
    p = amt(r, 10000, 300000)
    mt = rd + days(r.randint(3, 12))
    body = f"""
Dear {nm},

Reminder: your fixed deposit ****{acc[-4:]} (AED {wes(p)}) matures on {f_long(mt)}. It is set to roll over automatically. No action is needed unless you want to change this.

Abu Dhabi Commercial Bank PJSC
"""
    return case('renewal_notice', 'AE', 'ADCB <adcbalerts@adcb.com>',
                'Fixed deposit maturity reminder', body, '+04:00', ra,
                ['uae', 'rollover_notice'],
                dexp('renewed', 'Abu Dhabi Commercial Bank PJSC', ['adcb', 'abu dhabi commercial bank'], 'AED', 'AE',
                     p, None, None, mt, None, acc[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_fab(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    td = f'TD{digits(r, 10)}'
    p = amt(r, 25000, 500000, paise=False, step=5000)
    mt = rd + days(r.randint(5, 15))
    bps = pick_rate(r, 300, 430)
    body = f"""
Dear {nm},

Your term deposit {td} for AED {wes(p)} is due to mature on {f_slash(mt)}. Under your standing instruction it will be renewed for another term. Today's rate for the same tenor is {rate_s(bps)}% p.a.

First Abu Dhabi Bank PJSC
"""
    return case('renewal_notice', 'AE', 'FAB <customerservice@bankfab.com>',
                'Term deposit maturity notice', body, '+04:00', ra,
                ['uae', 'auto_renewal_notice', 'current_rate'],
                dexp('renewed', 'First Abu Dhabi Bank PJSC', ['fab', 'first abu dhabi'], 'AED', 'AE',
                     p, bps, None, mt, None, last4(td), alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_federal(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 14)
    p = amt(r, 50000, 800000)
    mt = rd + days(r.randint(5, 20))
    body = f"""
Dear {nm},

Your Fixed Deposit {acc} of Rs. {inr(p)} matures on {f_mon(mt)}. It will be auto renewed for the original period at the prevailing rate.

Federal Bank Ltd.
"""
    return case('renewal_notice', 'IN', 'Federal Bank <alerts@federalbank.co.in>',
                'Fixed deposit maturing', body, '+05:30', ra,
                ['private', 'auto_renewal_notice'],
                dexp('renewed', 'Federal Bank Ltd.', ['federal bank', 'federal'], 'INR', 'IN',
                     p, None, None, mt, None, acc[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_rakbank(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 13)
    p = amt(r, 10000, 200000, paise=False, step=1000)
    mt = rd + days(r.randint(4, 12))
    body = f"""
Dear {nm},

Your fixed deposit no. {acc} of AED {wes(p)} matures on {f_dash(mt)} and will be auto-renewed.

RAKBANK
"""
    return case('renewal_notice', 'AE', 'RAKBANK <alerts@rakbank.ae>',
                'Fixed deposit auto renewal', body, '+04:00', ra,
                ['uae', 'auto_renewal_notice', 'short'],
                dexp('renewed', 'The National Bank of Ras Al Khaimah (P.S.C.)', ['rakbank', 'ras al khaimah'], 'AED', 'AE',
                     p, None, None, mt, None, acc[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_kotak(r):
    rd, ra = recv(r)
    fd = digits(r, 10)
    p = amt(r, 10000, 300000)
    mt = rd + days(r.randint(3, 10))
    body = f"""
Your Kotak FD xx{fd[-4:]} of Rs.{inr(p)} matures on {f_mon2(mt)} & will be auto renewed. To change, visit net banking. -Kotak Mahindra Bank
"""
    return case('renewal_notice', 'IN', 'Kotak Mahindra Bank <alerts@kotak.com>',
                'FD maturing', body, '+05:30', ra,
                ['private', 'sms_style', 'auto_renewal_notice'],
                dexp('renewed', 'Kotak Mahindra Bank', ['kotak'], 'INR', 'IN',
                     p, None, None, mt, None, fd[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_union(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 15)
    p = amt(r, 20000, 300000)
    mt = rd + days(r.randint(5, 15))
    ma = p + amt(r, 1000, 30000)
    body = f"""
Dear {nm},

Term deposit A/c {acc} (principal Rs. {inr(p)}) is due for maturity on {f_slash(mt)} with maturity amount Rs. {inr(ma)}. The deposit will be renewed automatically for the same period.

Union Bank of India
"""
    return case('renewal_notice', 'IN', 'Union Bank of India <alerts@unionbankofindia.bank.in>',
                'Deposit due for maturity', body, '+05:30', ra,
                ['psu', 'auto_renewal_notice'],
                dexp('renewed', 'Union Bank of India', ['union bank'], 'INR', 'IN',
                     p, None, None, mt, ma, acc[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_emirates_islamic(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    acc = digits(r, 12)
    p = amt(r, 10000, 250000, paise=False, step=1000)
    mt = rd + days(r.randint(4, 14))
    body = f"""
Dear {nm},

Your Wakala deposit {acc} of AED {wes(p)} will mature on {f_us(mt)}. As per your instructions, the deposit will be rolled over at the expected profit rate applicable on the maturity date.

Emirates Islamic Bank PJSC
"""
    return case('renewal_notice', 'AE', 'Emirates Islamic <alerts@emiratesislamic.ae>',
                'Upcoming Wakala deposit rollover', body, '+04:00', ra,
                ['uae', 'islamic', 'rollover_notice'],
                dexp('renewed', 'Emirates Islamic Bank PJSC', ['emirates islamic'], 'AED', 'AE',
                     p, None, None, mt, None, acc[-4:], alt='matured'))


@dep_pos('renewal_notice', 1)
def nt_karur_vysya(r):
    rd, ra = recv(r)
    nm = name(r)
    acc = digits(r, 16)
    p = amt(r, 25000, 400000)
    mt = rd + days(r.randint(5, 20))
    body = f"""
Dear {nm},

This is to inform you that your term deposit no. {acc} for Rs. {inr(p)} falls due on {f_dot(mt)}. Since you have opted for auto renewal, the deposit will be renewed for the same period at the rate in force on the due date.

Karur Vysya Bank
"""
    return case('renewal_notice', 'IN', 'Karur Vysya Bank <alerts@kvbmail.com>',
                'Term deposit falling due', body, '+05:30', ra,
                ['private', 'auto_renewal_notice', 'dot_dates'],
                dexp('renewed', 'Karur Vysya Bank', ['karur vysya', 'kvb'], 'INR', 'IN',
                     p, None, None, mt, None, acc[-4:], alt='matured'))


# ==========================================================================
# FD NEGATIVES
# ==========================================================================

DEP_NEG = []


def dep_neg(source, n=1):
    def deco(f):
        DEP_NEG.append((source, f, n))
        return f
    return deco


@dep_neg('fneg_rate_card', 3)
def f_rate_card(r):
    ae = r.random() < 0.4
    rd, ra = recv(r, tz='+04:00' if ae else '+05:30')
    if ae:
        rows = '\n'.join(f'{t:<12} {rate_s(pick_rate(r, 250, 450))}%' for t in ['1 month', '3 months', '6 months', '12 months'])
        body = f"""
New Fixed Deposit rates effective {f_long(rd)}

Tenor        Rate (AED, deposits AED 10,000 to 4,999,999)
{rows}

Lock in today's rates. Open a Fixed Deposit in the app in under a minute.

Commercial Bank of Dubai PSC. Rates are subject to change without notice.
"""
        return neg('fneg_rate_card', 'AE', 'CBD <offers@cbd.ae>',
                   'New Fixed Deposit rates', body, '+04:00', ra, ['rate_card', 'marketing'])
    rows = '\n'.join(f'{t:<26} {rate_s(pick_rate(r, 600, 720))}%   {rate_s(pick_rate(r, 650, 770))}%'
                     for t in ['7 days to 45 days', '1 year to < 2 years', '2 years to < 3 years', '444 days (special)', '5 years'])
    body = f"""
Revision in interest rates on domestic term deposits (below Rs. 3 crore) w.e.f. {f_slash(rd)}

Tenor                      General    Senior citizens
{rows}

The revised rates apply to fresh deposits and renewals of existing deposits.

Punjab National Bank
"""
    return neg('fneg_rate_card', 'IN', 'PNB <pnbalerts@pnb.bank.in>',
               'Revision in term deposit interest rates', body, '+05:30', ra,
               ['rate_card'])


@dep_neg('fneg_calculator', 2)
def f_calc(r):
    rd, ra = recv(r)
    p = r.choice([100000, 200000, 500000]) * 100
    bps = pick_rate(r, 700, 800)
    mo = r.choice([12, 24, 36])
    ma = mat_q(p, bps, D(2027, 1, 1), add_months(D(2027, 1, 1), mo))
    body = f"""
Your FD calculation

Deposit amount: Rs. {inr(p)}
Tenure: {mo} months
Interest rate: {rate_s(bps)}% p.a.
You will get: Rs. {inr(ma)} at maturity

Ready to invest? Book this FD in 2 minutes.

This is an illustration only. Stable Money.
"""
    return neg('fneg_calculator', 'IN', 'Stable Money <hello@stablemoney.in>',
               'Here is your FD calculation', body, '+05:30', ra, ['calculator', 'illustration'])


@dep_neg('fneg_interest_cert', 2)
def f_int_cert(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

Please find attached your interest certificate for the financial year {rd.year - 1}-{rd.year % 100} (provisional for {rd.year}-{(rd.year + 1) % 100}) for all deposits held under Customer ID {digits(r, 9)}.

Total interest paid/accrued on term deposits: Rs. {inr(amt(r, 4000, 90000))}
TDS deducted: Rs. {inr(amt(r, 0, 9000))}

The password to open the PDF is your PAN in capital letters.

ICICI Bank Limited
"""
    return neg('fneg_interest_cert', 'IN', 'ICICI Bank <statements@icicibank.com>',
               'Interest certificate', body, '+05:30', ra, ['interest_cert'])


@dep_neg('fneg_tds_cert', 2)
def f_tds(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

Form 16A (TDS certificate) for the quarter {r.choice(['July to September', 'April to June'])} {rd.year} is attached.

Nature of payment: Interest other than interest on securities (Section 194A)
Amount paid/credited: Rs. {inr(amt(r, 6000, 80000))}
TDS deducted: Rs. {inr(amt(r, 600, 8000))}

HDFC Bank Limited
"""
    return neg('fneg_tds_cert', 'IN', 'HDFC Bank <tds@hdfcbank.net>',
               'Form 16A for the quarter', body, '+05:30', ra, ['tds_cert'])


@dep_neg('fneg_15g', 2)
def f_15g(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

If your total income is below the taxable limit, submit Form 15G (or Form 15H if you are 60 or above) for the financial year {rd.year}-{(rd.year + 1) % 100} to avoid TDS on interest from your deposits. You can submit it in a few clicks on NetBanking > Service Requests > Form 15G/H.

Bank of Baroda
"""
    return neg('fneg_15g', 'IN', 'Bank of Baroda <alerts@bankofbaroda.com>',
               'Submit Form 15G/15H to avoid TDS', body, '+05:30', ra, ['15g'])


@dep_neg('fneg_ppf', 2)
def f_ppf(r):
    rd, ra = recv(r)
    nm = name(r)
    a = r.choice([50000, 100000, 150000, 25000]) * 100
    body = f"""
Dear {nm},

Rs. {inr(a)} has been deposited to your PPF account {mask_mid(digits(r, 11))} on {f_slash(rd)}.

Deposits this financial year: Rs. {inr(a)}
PPF interest rate: 7.10% p.a. (compounded annually)
Balance: Rs. {inr(amt(r, 200000, 2000000))}

State Bank of India
"""
    return neg('fneg_ppf', 'IN', 'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
               'PPF deposit successful', body, '+05:30', ra, ['small_savings', 'ppf'])


@dep_neg('fneg_rd', 2)
def f_rd(r):
    rd, ra = recv(r)
    nm = name(r)
    inst = r.choice([2000, 5000, 10000]) * 100
    mt = add_months(rd, r.choice([12, 24, 36]))
    body = f"""
Dear {nm},

Your Recurring Deposit has been opened.

RD account number : {digits(r, 12)}
Monthly instalment: Rs. {inr(inst)}
Interest rate     : {rate_s(pick_rate(r, 650, 725))}% p.a.
Maturity date     : {f_mon(mt)}
Instalment date   : {ordn(rd.day)} of every month

ICICI Bank Limited
"""
    return neg('fneg_rd', 'IN', 'ICICI Bank <customercare@icicibank.com>',
               'Recurring Deposit opened', body, '+05:30', ra, ['rd'])


@dep_neg('fneg_nsc', 1)
def f_nsc(r):
    rd, ra = recv(r)
    nm = name(r)
    a = r.choice([10000, 50000, 100000]) * 100
    body = f"""
Dear {nm},

National Savings Certificate (VIII Issue) purchased.

Certificate no.: {digits(r, 10)}
Amount: Rs. {inr(a)}
Rate: 7.7% compounded annually
Maturity: {f_dash(add_months(rd, 60))}

India Post - Department of Posts
"""
    return neg('fneg_nsc', 'IN', 'India Post <ebanking@indiapost.gov.in>',
               'NSC purchase confirmation', body, '+05:30', ra, ['small_savings', 'nsc'])


@dep_neg('fneg_ssy', 1)
def f_ssy(r):
    rd, ra = recv(r)
    body = f"""
Deposit of Rs. {inr(r.choice([12500, 50000, 150000]) * 100)} received in Sukanya Samriddhi Account {mask_mid(digits(r, 10))} on {f_slash(rd)}. Current rate 8.2% p.a. -Canara Bank
"""
    return neg('fneg_ssy', 'IN', 'Canara Bank <canarabank@canarabank.com>',
               'SSY deposit received', body, '+05:30', ra, ['small_savings', 'ssy'])


@dep_neg('fneg_scss', 1)
def f_scss(r):
    rd, ra = recv(r)
    body = f"""
Quarterly interest of Rs. {inr(amt(r, 8000, 60000))} on your Senior Citizens Savings Scheme account {mask_mid(digits(r, 11))} credited to SB a/c on {f_dash(rd)}. -Union Bank of India
"""
    return neg('fneg_scss', 'IN', 'Union Bank of India <alerts@unionbankofindia.bank.in>',
               'SCSS interest credited', body, '+05:30', ra, ['small_savings', 'scss'])


@dep_neg('fneg_pomis', 1)
def f_pomis(r):
    rd, ra = recv(r)
    body = f"""
Dear Customer, monthly interest of Rs. {inr(amt(r, 2000, 9000))} for your Monthly Income Scheme account {digits(r, 10)} has been credited to your post office savings account. -India Post
"""
    return neg('fneg_pomis', 'IN', 'India Post <ebanking@indiapost.gov.in>',
               'MIS interest credited', body, '+05:30', ra, ['small_savings', 'mis'])


@dep_neg('fneg_sb_interest', 2)
def f_sb_int(r):
    ae = r.random() < .5
    rd, ra = recv(r, tz='+04:00' if ae else '+05:30')
    if ae:
        body = f"""
Profit of AED {wes(amt(r, 5, 400))} for {MONTHS[(rd.month - 2) % 12]} has been credited to your savings account ****{digits(r, 4)} at the expected profit rate of {rate_s(pick_rate(r, 50, 350))}% p.a. - Emirates Islamic
"""
        return neg('fneg_sb_interest', 'AE', 'Emirates Islamic <alerts@emiratesislamic.ae>',
                   'Profit credited', body, '+04:00', ra, ['sb_interest', 'islamic'])
    body = f"""
Dear Customer, interest of Rs.{inr(amt(r, 50, 6000))} credited to your savings a/c XX{digits(r, 4)} on {f_dash(rd)}. Savings rate {rate_s(pick_rate(r, 250, 400))}% p.a. -Federal Bank
"""
    return neg('fneg_sb_interest', 'IN', 'Federal Bank <alerts@federalbank.co.in>',
               'Interest credited', body, '+05:30', ra, ['sb_interest'])


@dep_neg('fneg_fd_interest_payout', 2)
def f_fd_payout(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

Monthly interest of Rs. {inr(amt(r, 800, 12000))} on your Fixed Deposit XXXXXXXX{digits(r, 4)} has been credited to your savings account on {f_slash(rd)}. TDS, if applicable, has been deducted.

IDFC FIRST Bank Limited
"""
    return neg('fneg_fd_interest_payout', 'IN', 'IDFC FIRST Bank <noreply@idfcfirstbank.com>',
               'FD interest credited', body, '+05:30', ra, ['fd_interest_payout'])


@dep_neg('fneg_lien', 2)
def f_lien(r):
    ae = r.random() < .5
    rd, ra = recv(r, tz='+04:00' if ae else '+05:30')
    nm = name(r, ae)
    cur = 'AED' if ae else 'Rs.'
    a = amt(r, 10000, 200000, paise=False, step=1000)
    body = f"""
Dear {nm},

A lien of {cur} {wes(a) if ae else inr(a)} has been marked on your fixed deposit {mask_mid(digits(r, 12))} as security for your {r.choice(['secured credit card', 'overdraft facility', 'bank guarantee'])}. The deposit cannot be closed while the lien is active.

{'Mashreq Bank PSC' if ae else 'Kotak Mahindra Bank'}
"""
    return neg('fneg_lien', 'AE' if ae else 'IN',
               'Mashreq <alerts@mashreq.com>' if ae else 'Kotak Mahindra Bank <alerts@kotak.com>',
               'Lien marked on your deposit', body, '+04:00' if ae else '+05:30', ra, ['lien'])


@dep_neg('fneg_nomination', 1)
def f_nomination(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

Nomination has been registered for your fixed deposit account {mask_mid(digits(r, 14))}. Nominee: {r.choice(['Anitha', 'Rekha', 'Suresh'])} ({r.choice(['Spouse', 'Son', 'Mother'])}).

Bank of India
"""
    return neg('fneg_nomination', 'IN', 'Bank of India <boi.alerts@bankofindia.co.in>',
               'Nomination registered', body, '+05:30', ra, ['nomination'])


@dep_neg('fneg_loan_against_fd', 2)
def f_loan_fd(r):
    rd, ra = recv(r)
    nm = name(r)
    lim = amt(r, 50000, 900000, paise=False, step=5000)
    body = f"""
Dear {nm},

Your overdraft against fixed deposit has been sanctioned.

OD account: {digits(r, 14)}
Sanctioned limit: Rs. {inr(lim)}
Rate of interest: FD rate + 2.00% p.a.
Security: Fixed deposit {digits(r, 12)}

HDFC Bank Limited
"""
    return neg('fneg_loan_against_fd', 'IN', 'HDFC Bank <loans@hdfcbank.net>',
               'Overdraft against FD sanctioned', body, '+05:30', ra, ['loan_against_fd'])


@dep_neg('fneg_secured_card', 1)
def f_secured_card(r):
    rd, ra = recv(r)
    body = f"""
Congratulations! Your FD-backed credit card is approved.

Card limit: Rs. {inr(amt(r, 20000, 200000, paise=False, step=1000))} (90% of your FD)
FD with partner bank: SBM Bank India
Your FD keeps earning {rate_s(pick_rate(r, 650, 700))}% p.a.

OneCard
"""
    return neg('fneg_secured_card', 'IN', 'OneCard <hello@getonecard.app>',
               'Your card is approved', body, '+05:30', ra, ['secured_card'])


@dep_neg('fneg_booking_failed', 2)
def f_booking_failed(r):
    ae = r.random() < .4
    rd, ra = recv(r, tz='+04:00' if ae else '+05:30')
    nm = name(r, ae)
    if ae:
        body = f"""
Dear {nm},

We could not open your Fixed Deposit of AED {wes(amt(r, 5000, 100000, paise=False, step=1000))} because the debit account had insufficient balance. No deposit has been created. Please try again.

Emirates NBD Bank PJSC
"""
        return neg('fneg_booking_failed', 'AE', 'Emirates NBD <noreply@emiratesnbd.com>',
                   'Fixed Deposit request unsuccessful', body, '+04:00', ra, ['booking_failed'])
    body = f"""
Dear {nm},

Your request to book a Fixed Deposit of Rs. {inr(amt(r, 10000, 300000, paise=False, step=1000))} could not be processed due to a technical error. Any amount debited will be reversed within 3 working days.

Reference: {digits(r, 12)}

Axis Bank Ltd.
"""
    return neg('fneg_booking_failed', 'IN', 'Axis Bank <alerts@axisbank.com>',
               'FD booking failed', body, '+05:30', ra, ['booking_failed'])


@dep_neg('fneg_ncd', 1)
def f_ncd(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

Allotment of Secured Redeemable Non-Convertible Debentures

Issuer: {r.choice(['Muthoot Finance Limited', 'IIFL Finance Limited', 'Edelweiss Financial Services'])}
Series: {r.choice(['III', 'IV', 'VI'])} | Coupon: {rate_s(pick_rate(r, 875, 1025))}% p.a. payable monthly
Debentures allotted: {r.randint(10, 200)} of face value Rs. 1,000
Deemed date of allotment: {f_dash(rd)}
Tenor: {r.choice([24, 36, 60])} months

The NCDs have been credited to your demat account.

KFin Technologies Limited, Registrar to the Issue
"""
    return neg('fneg_ncd', 'IN', 'KFintech <ncd.allotment@kfintech.com>',
               'NCD allotment advice', body, '+05:30', ra, ['ncd'])


@dep_neg('fneg_sukuk', 1)
def f_sukuk(r):
    rd, ra = recv(r, tz='+04:00')
    body = f"""
Your subscription to the {r.choice(['Treasury Sukuk (T-Sukuk) 2 year', 'Ministry of Finance Treasury Bond'])} auction has been allotted.

Nominal amount: AED {wes(amt(r, 10000, 200000, paise=False, step=1000))}
Profit rate: {rate_s(pick_rate(r, 380, 460))}%
Settlement date: {f_slash(rd)}

Holdings are held in your custody account.

Emirates NBD Securities
"""
    return neg('fneg_sukuk', 'AE', 'Emirates NBD Securities <securities@emiratesnbd.com>',
               'Allotment confirmation', body, '+04:00', ra, ['sukuk'])


@dep_neg('fneg_debt_fund', 1)
def f_debt_fund(r):
    rd, ra = recv(r)
    nm = name(r)
    a = r.choice([50000, 100000, 200000]) * 100
    body = f"""
Dear {nm},

Your purchase of Rs. {inr(a)} in {r.choice(['Axis Liquid Fund - Direct Growth', 'ICICI Prudential Corporate Bond Fund - Direct Growth', 'HDFC Short Term Debt Fund - Direct Growth'])} has been processed at NAV {r.uniform(25, 3000):.4f} on {f_slash(rd)}.

CAMS, on behalf of the fund house. Mutual fund investments are subject to market risks.
"""
    return neg('fneg_debt_fund', 'IN', 'CAMS <donotreply@camsonline.com>',
               'Transaction confirmation', body, '+05:30', ra, ['debt_fund'])


@dep_neg('fneg_sgb_interest', 1)
def f_sgb_int(r):
    rd, ra = recv(r)
    body = f"""
Semi-annual interest of Rs. {inr(amt(r, 300, 9000))} at 2.50% p.a. on Sovereign Gold Bond {r.choice(['2019-20 Series V', '2020-21 Series II', '2021-22 Series IX'])} credited to your account XXXX{digits(r, 4)} on {f_dash(rd)}. -RBI / Receiving Office
"""
    return neg('fneg_sgb_interest', 'IN', 'SBI <donotreply.sbiinb@alerts.sbi.co.in>',
               'SGB interest credited', body, '+05:30', ra, ['sgb_interest'])


@dep_neg('fneg_statement_summary', 2)
def f_stmt_summary(r):
    ae = r.random() < .5
    rd, ra = recv(r, tz='+04:00' if ae else '+05:30')
    nm = name(r, ae)
    fmt = wes if ae else inr
    cur = 'AED' if ae else 'INR'
    fds = '\n'.join(f'  {mask_mid(digits(r, 12))}  {cur} {fmt(amt(r, 10000, 300000, paise=False, step=1000)):>14}  {rate_s(pick_rate(r, 300 if ae else 600, 450 if ae else 750))}%  matures {f_slash(rd + days(r.randint(30, 300)))}'
                    for _ in range(r.randint(2, 3)))
    body = f"""
Dear {nm},

Your consolidated statement for {MONTHS[(rd.month - 2) % 12]} {rd.year} is attached.

Relationship summary
Savings / current  : {cur} {fmt(amt(r, 5000, 200000))}
Fixed deposits
{fds}
Credit cards       : {cur} {fmt(amt(r, 0, 20000))} outstanding

{'Emirates NBD Bank PJSC' if ae else 'Kotak Mahindra Bank'}
"""
    return neg('fneg_statement_summary', 'AE' if ae else 'IN',
               'Emirates NBD <estatements@emiratesnbd.com>' if ae else 'Kotak Mahindra Bank <statements@kotak.com>',
               'Your consolidated statement', body, '+04:00' if ae else '+05:30', ra, ['statement'])


@dep_neg('fneg_security_deposit', 2)
def f_security_dep(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    if r.random() < .5:
        body = f"""
Dear {nm},

Your DEWA account {digits(r, 10)} has been activated. A refundable security deposit of AED {r.choice(['2,000.00', '4,000.00', '1,000.00'])} has been charged and will be refunded when you close the account.

Dubai Electricity and Water Authority
"""
        return neg('fneg_security_deposit', 'AE', 'DEWA <noreply@dewa.gov.ae>',
                   'Account activated', body, '+04:00', ra, ['security_deposit'])
    body = f"""
Dear {nm},

Your security deposit of AED {wes(amt(r, 3000, 12000, paise=False, step=500))} for {r.choice(['Apartment 1204, JLT Cluster D', 'Villa 18, Arabian Ranches', 'Unit 709, Al Barsha 1'])} has been refunded after the move out inspection, less AED {wes(amt(r, 0, 900, paise=False, step=50))} for repainting.

Property Management Team
"""
    return neg('fneg_security_deposit', 'AE', 'Property Management <pm@realty-dxb.ae>',
               'Security deposit refund', body, '+04:00', ra, ['security_deposit'])


@dep_neg('fneg_dicgc', 1)
def f_dicgc(r):
    rd, ra = recv(r)
    body = """
Know your deposit insurance

All deposits in banks, savings, current, fixed and recurring, are insured by the Deposit Insurance and Credit Guarantee Corporation (DICGC) up to Rs. 5 lakh per depositor per bank, including principal and interest.

DICGC, a wholly owned subsidiary of the Reserve Bank of India. Issued in public interest.
"""
    return neg('fneg_dicgc', 'IN', 'RBI Kehta Hai <rbikehtahai@rbi.org.in>',
               'Is your money insured?', body, '+05:30', ra, ['dicgc'])


@dep_neg('fneg_corporate_fd_ad', 2)
def f_corp_ad(r):
    rd, ra = recv(r)
    body = f"""
Earn up to {rate_s(pick_rate(r, 800, 870))}% p.a. with Mahindra Finance Fixed Deposits

- CRISIL AAA/Stable rated
- Extra 0.25% for senior citizens
- Tenures from 12 to 60 months
- Minimum deposit Rs. 5,000

Invest online: mahindrafinance.com/fd

Mahindra & Mahindra Financial Services Limited. Deposits are not insured by DICGC. Please read the application form carefully.
"""
    return neg('fneg_corporate_fd_ad', 'IN', 'Mahindra Finance <fd@mahindrafinance.com>',
               'Earn more on your savings', body, '+05:30', ra, ['marketing', 'corporate_fd'])


@dep_neg('fneg_otp', 2)
def f_otp(r):
    ae = r.random() < .5
    rd, ra = recv(r, tz='+04:00' if ae else '+05:30')
    bank = 'ADCB' if ae else 'HDFC Bank'
    body = f"""
{digits(r, 6)} is your OTP to {'open a Fixed Deposit of AED ' + wes(amt(r, 5000, 100000, paise=False, step=1000)) if ae else 'book FD of Rs.' + inr(amt(r, 10000, 300000, paise=False, step=1000))}. Valid for 5 minutes. Do not share. -{bank}
"""
    return neg('fneg_otp', 'AE' if ae else 'IN',
               f'{bank} <{"adcbalerts@adcb.com" if ae else "alerts@hdfcbank.net"}>',
               'OTP', body, '+04:00' if ae else '+05:30', ra, ['otp'])


@dep_neg('fneg_kyc', 1)
def f_kyc(r):
    rd, ra = recv(r, tz='+04:00')
    nm = name(r, True)
    body = f"""
Dear {nm},

Your Emirates ID linked to your accounts expires on {f_slash(rd + days(r.randint(5, 25)))}. Please update it in the app to keep your accounts and deposits active. Accounts with expired documents may be blocked as per Central Bank of the UAE regulations.

Abu Dhabi Islamic Bank PJSC
"""
    return neg('fneg_kyc', 'AE', 'ADIB <customerservice@adib.ae>',
               'Update your Emirates ID', body, '+04:00', ra, ['kyc'])


@dep_neg('fneg_cash_deposit', 2)
def f_cash_dep(r):
    ae = r.random() < .6
    rd, ra = recv(r, tz='+04:00' if ae else '+05:30')
    if ae:
        body = f"""
Cash deposit of AED {wes(amt(r, 500, 20000, paise=False, step=50))} to your account ****{digits(r, 4)} at CDM {r.choice(['Mall of the Emirates', 'Deira City Centre', 'Al Wahda Mall'])} was successful on {f_slash(rd)}. Available balance AED {wes(amt(r, 1000, 90000))}. - RAKBANK
"""
        return neg('fneg_cash_deposit', 'AE', 'RAKBANK <alerts@rakbank.ae>',
                   'Cash deposit successful', body, '+04:00', ra, ['cash_deposit'])
    body = f"""
Rs.{inr(amt(r, 1000, 50000, paise=False, step=100))} deposited in cash to A/c XX{digits(r, 4)} on {f_dash(rd)} at branch {r.choice(['Kakkanad', 'Baner', 'Jayanagar'])}. Avl Bal Rs.{inr(amt(r, 5000, 200000))} -Federal Bank
"""
    return neg('fneg_cash_deposit', 'IN', 'Federal Bank <alerts@federalbank.co.in>',
               'Cash deposit', body, '+05:30', ra, ['cash_deposit'])


@dep_neg('fneg_cheque_deposit', 1)
def f_cheque(r):
    rd, ra = recv(r, tz='+04:00')
    body = f"""
Your cheque no. {digits(r, 6)} for AED {wes(amt(r, 1000, 80000))} deposited on {f_slash(rd)} has been sent for clearing. Funds will be available after clearance. - Emirates NBD
"""
    return neg('fneg_cheque_deposit', 'AE', 'Emirates NBD <noreply@emiratesnbd.com>',
               'Cheque deposited', body, '+04:00', ra, ['cheque_deposit'])


@dep_neg('fneg_savings_promo', 1)
def f_savings_promo(r):
    rd, ra = recv(r, tz='+04:00')
    body = f"""
Your money could be working harder.

Earn up to {rate_s(pick_rate(r, 400, 600))}% p.a. with a Fixed Saving Space, or {rate_s(pick_rate(r, 200, 350))}% p.a. on an instant access Saving Space. Open one in seconds in the app.

Wio Bank PJSC. Rates as of {f_long(rd)} and subject to change.
"""
    return neg('fneg_savings_promo', 'AE', 'Wio Bank <hello@wio.io>',
               'Put your savings to work', body, '+04:00', ra, ['marketing'])


@dep_neg('fneg_ais', 1)
def f_ais(r):
    rd, ra = recv(r)
    body = f"""
Annual Information Statement (AIS) updated

Information relating to interest from deposits (SFT-005 / TDS 194A) has been updated in your AIS for FY {rd.year - 1}-{rd.year % 100}. Total reported interest: Rs. {inr(amt(r, 10000, 150000))}. Log in to the e-filing portal to view and give feedback.

Income Tax Department, Government of India
"""
    return neg('fneg_ais', 'IN', 'Income Tax Department <ais@insight.gov.in>',
               'Your AIS has been updated', body, '+05:30', ra, ['tax'])


@dep_neg('fneg_fmp', 1)
def f_fmp(r):
    rd, ra = recv(r)
    nm = name(r)
    body = f"""
Dear {nm},

Your units in {r.choice(['SBI Fixed Maturity Plan Series 52 (1100 days)', 'Nippon India Fixed Horizon Fund XLV Series 7'])} have matured on {f_slash(rd)}. Redemption proceeds of Rs. {inr(amt(r, 50000, 600000))} will be credited to your registered bank account within 3 business days.

KFin Technologies Limited
"""
    return neg('fneg_fmp', 'IN', 'KFintech <service@kfintech.com>',
               'Maturity of your scheme', body, '+05:30', ra, ['fmp'])


@dep_neg('fneg_tbill', 1)
def f_tbill(r):
    rd, ra = recv(r)
    body = f"""
RBI Retail Direct: your bid in the 364 day Treasury Bill auction dated {f_slash(rd)} has been allotted. Face value Rs. {inr(amt(r, 25000, 500000, paise=False, step=25000))}, cut-off yield {rate_s(pick_rate(r, 590, 660))}%. Securities credited to your Retail Direct Gilt account.
"""
    return neg('fneg_tbill', 'IN', 'RBI Retail Direct <noreply@rbiretaildirect.org.in>',
               'Bid allotted', body, '+05:30', ra, ['tbill'])


# ==========================================================================
# DEPOSITORY CAS (consolidated account statements)
# ==========================================================================

def isin_check(body11):
    s = ''.join(str(int(c, 36)) for c in body11)
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return body11 + str((10 - total % 10) % 10)


def isin_eq(r):
    return isin_check(f'INE{digits(r, 3)}{r.choice("ABCDEFGHJKLMNPQRSTUVWXYZ")}01{digits(r, 2)}')


def isin_ncd(r, kind='07'):
    return isin_check(f'INE{digits(r, 3)}{r.choice("ABCDEFGHJKLMN")}{kind}{r.choice("ABCDEFGHJKLMNPQRSTUVWXYZ")}{digits(r, 1)}')


def isin_mf(r):
    return isin_check(f'INF{digits(r, 3)}{r.choice("ABCDKLMNP")}01{r.choice("ABCDEFGHJKLMNPQRSTUVWXYZ")}{digits(r, 1)}')


def isin_gsec(r, year):
    return isin_check(f'IN0020{year}{digits(r, 3)}'[:11])


def isin_sdl(r, state, year):
    return isin_check(f'IN{state}20{year % 100:02d}{digits(r, 4)}'[:11])


def isin_tbill(r, year, letter):
    return isin_check(f'IN002{year % 100:02d}{letter}{digits(r, 3)}'[:11])


def money2(m):
    return wes(m)


def cas_value(units, price_paise):
    return int(round(units * price_paise))


CAS = []


def cas1_nsdl_sections(r):
    """NSDL CAS, one NSDL account, section tables, SGB and MF folios."""
    money2 = inr  # NSDL prints Indian digit grouping
    eqs = [(isin_eq(r), n, q, px) for n, q, px in [
        ('INFOSYS LIMITED', 40, 187250), ('ITC LIMITED', 250, 43610),
        ('LARSEN AND TOUBRO LIMITED', 15, 368525)]]
    b1 = dict(isin=isin_ncd(r, '07'), name='9.25% MUTHOOT FINANCE LIMITED SR 34 NCD 12AP29',
              coupon=925, mat=D(2029, 4, 12), fv=100000, units=75, px=101425)
    b2 = dict(isin=isin_ncd(r, '08'), name='7.68% POWER FINANCE CORPORATION LTD SR 241 BOND 15JL34',
              coupon=768, mat=D(2034, 7, 15), fv=10000000, units=2, px=10208500)
    g1 = dict(isin=isin_gsec(r, 2023), name='7.18% GOVERNMENT OF INDIA 2033',
              coupon=718, year=2033, fv=10000, units=600, px=10162)
    g2 = dict(isin=isin_sdl(r, '29', 2025), name='7.26% STATE DEVELOPMENT LOAN TAMIL NADU 2035',
              coupon=726, mat=D(2035, 2, 26), fv=10000, units=300, px=10049)
    sgb = dict(isin=isin_check('IN0020210' + digits(r, 2)), name='SGB 2021-22 SERIES VIII',
               coupon=250, mat=D(2029, 11, 29), units=30, px=1289600)
    mfs = [(isin_mf(r), 'ICICI PRUDENTIAL GILT FUND - DIRECT PLAN - GROWTH', '1234567/89', 812.441, 10411),
           (isin_mf(r), 'HDFC CORPORATE BOND FUND - DIRECT PLAN - GROWTH', '24681357/12', 1520.003, 3312)]
    nm = name(r)
    lines = []
    A = lines.append
    A('NSDL')
    A('National Securities Depository Limited')
    A('Consolidated Account Statement (CAS)')
    A('For the period 01-Nov-2026 to 30-Nov-2026')
    A('')
    A(f'{nm.upper()}')
    A(f'PAN: XXXXX{digits(r, 4)}X')
    A('FLAT 3B, PALM GROVE APARTMENTS, KAKKANAD, KOCHI 682030')
    A('')
    A('Summary of value of holdings as on 30-Nov-2026')
    A('Account type          Account details                    Value in Rs.')
    tot_eq = sum(q * px for _, _, q, px in eqs)
    vals = {}
    for h in (b1, b2, g1, g2, sgb):
        vals[h['isin']] = cas_value(h['units'], h['px'])
    tot_demat = tot_eq + sum(vals.values())
    tot_mf = sum(int(round(u * n)) for *_, u, n in mfs)
    dpid, cid = f'IN30{digits(r, 4)}', digits(r, 8)
    A(f'NSDL Demat Account    DP ID {dpid} Client ID {cid}  {money2(tot_demat)}')
    A(f'Mutual Fund Folios    2 folios                          {money2(tot_mf)}')
    A(f'Grand Total                                             {money2(tot_demat + tot_mf)}')
    A('')
    A('NSDL Demat Account')
    A(f'DP Name: GEOJIT FINANCIAL SERVICES LTD    DP ID: {dpid}    Client ID: {cid}')
    A('')
    A('Equities (E)')
    A('ISIN           Security                          Face Value  No. of Shares  Market Price (Rs.)  Value (Rs.)')
    for i, n, q, px in eqs:
        A(f'{i}   {n:<33} {"5.00":>10}  {q:>13}  {money2(px):>18}  {money2(q * px):>12}')
    A(f'Sub Total                                                                                 {money2(tot_eq)}')
    A('')
    A('Corporate Bonds (B)')
    A('ISIN           Security                                              Coupon   Maturity     Face Value     No. of Bonds  Market Price   Value (Rs.)')
    for h in (b1, b2):
        A(f'{h["isin"]}   {h["name"]:<53} {h["coupon"] / 100:.2f}%   {f_mon(h["mat"])}  {money2(h["fv"]):>13}  {h["units"]:>12}  {money2(h["px"]):>12}  {money2(vals[h["isin"]]):>12}')
    A('')
    A('Government Securities (G)')
    A('ISIN           Security                                      Coupon   Maturity     Face Value  Quantity  Market Price  Value (Rs.)')
    A(f'{g1["isin"]}   {g1["name"]:<45} {g1["coupon"] / 100:.2f}%   2033         {money2(g1["fv"]):>10}  {g1["units"]:>8}  {money2(g1["px"]):>12}  {money2(vals[g1["isin"]]):>11}')
    A(f'{g2["isin"]}   {g2["name"]:<45} {g2["coupon"] / 100:.2f}%   {f_mon(g2["mat"])}  {money2(g2["fv"]):>10}  {g2["units"]:>8}  {money2(g2["px"]):>12}  {money2(vals[g2["isin"]]):>11}')
    A('')
    A('Sovereign Gold Bonds (SGB)')
    A('ISIN           Series                     Interest  Maturity     Units (grams)  Price per gram  Value (Rs.)')
    A(f'{sgb["isin"]}   {sgb["name"]:<26} 2.50%     {f_mon(sgb["mat"])}  {sgb["units"]:>13}  {money2(sgb["px"]):>14}  {money2(vals[sgb["isin"]]):>11}')
    A('')
    A('Mutual Fund Folios (F)')
    A('ISIN           Scheme Name                                         Folio No.     Closing Units  NAV (Rs.)   Value (Rs.)')
    for i, n, f, u, nav in mfs:
        A(f'{i}   {n:<51} {f:<13} {u:>13.3f}  {nav / 100:>9.4f}  {money2(int(round(u * nav))):>12}')
    A('')
    A('Transactions for the period 01-Nov-2026 to 30-Nov-2026')
    A('No transactions during the period.')
    A('')
    A('This is a system generated statement. Investors are requested to report discrepancies, if any, to their Depository Participant.')
    labels = [
        dict(isin=b1['isin'], security='corporateBond', units=b1['units'], value_minor=vals[b1['isin']],
             coupon_bps=925, face_value_minor=b1['fv'], matures_on=iso(b1['mat'])),
        dict(isin=b2['isin'], security='corporateBond', units=b2['units'], value_minor=vals[b2['isin']],
             coupon_bps=768, face_value_minor=b2['fv'], matures_on=iso(b2['mat'])),
        dict(isin=g1['isin'], security='government', units=g1['units'], value_minor=vals[g1['isin']],
             coupon_bps=718, face_value_minor=g1['fv'], maturity_year=2033),
        dict(isin=g2['isin'], security='government', units=g2['units'], value_minor=vals[g2['isin']],
             coupon_bps=726, face_value_minor=g2['fv'], matures_on=iso(g2['mat'])),
        dict(isin=sgb['isin'], security='goldBond', units=sgb['units'], value_minor=vals[sgb['isin']],
             coupon_bps=250, matures_on=iso(sgb['mat'])),
    ]
    return dict(id='cas9_01_nsdl_sections', depository='nsdl', statement_date='2026-11-30',
                equities=3, funds=2, tags=['nsdl', 'section_tables', 'sgb_section', 'sdl', 'gilt_and_bond_funds_skipped'],
                text='\n'.join(lines) + '\n', holdings=labels)


def cas2_cdsl_encoded(r):
    """CDSL CAS, holding statement with encoded security names."""
    eqs = [(isin_eq(r), n, q, px) for n, q, px in [
        ('HDFC BANK LIMITED-EQ', 60, 176840), ('TATA MOTORS LTD-EQ', 120, 71255),
        ('ASIAN PAINTS LIMITED-EQ', 10, 248710), ('NTPC LTD-EQ', 300, 36420)]]
    etf = (isin_mf(r), 'NIPPON INDIA ETF GOLD BEES', 500, 7212)
    n1 = dict(isin=isin_ncd(r, '07'), name='SHRIRAM FINANCE LIMITED SR-IV 9.10 NCD 15MR29 FVRS1000',
              coupon=910, mat=D(2029, 3, 15), fv=100000, units=120, px=101180)
    n2 = dict(isin=isin_ncd(r, '08'), name='REC LIMITED 7.55 BD 11MY33 FVRS1LAC',
              coupon=755, mat=D(2033, 5, 11), fv=10000000, units=1, px=10115000)
    tb = dict(isin=isin_tbill(r, 2027, 'Z'), name='GOI TBILL 364D 22JL27', mat=D(2027, 7, 22),
              units=1000, px=9562)
    sdl = dict(isin=isin_sdl(r, '19', 2024), name='SDL KARNATAKA 7.42 2034', coupon=742, year=2034,
               units=200, px=10085)
    sgb = dict(isin=isin_check('IN0020200' + digits(r, 2)), name='SGB AUG 2028 SR-V 2.50%', coupon=250,
               year=2028, units=12, px=1291000)
    vals = {h['isin']: cas_value(h['units'], h['px']) for h in (n1, n2, tb, sdl, sgb)}
    nm = name(r)
    bo = f'1208{digits(r, 12)}'
    L = []
    A = L.append
    A('Central Depository Services (India) Limited')
    A('CONSOLIDATED ACCOUNT STATEMENT')
    A(f'Statement Period : 01-11-2026 to 30-11-2026')
    A('')
    A(f'{nm.upper()}')
    A(f'BO ID : {bo}    DP : ZERODHA BROKING LIMITED    Status : Active')
    A('')
    A('HOLDING STATEMENT AS ON 30-11-2026')
    A('ISIN          Security                                                Current Bal  Free Bal  Pledge Bal  Lock-in Bal  Market Price  Value')
    rows = [(i, n, q, px) for i, n, q, px in eqs] + [(etf[0], etf[1], etf[2], etf[3])]
    for h in (n1, n2, tb, sdl, sgb):
        rows.append((h['isin'], h['name'], h['units'], h['px']))
    r.shuffle(rows)
    for i, n, q, px in rows:
        A(f'{i}  {n:<55} {q:>11.3f} {q:>9.3f} {0:>11.3f} {0:>12.3f} {money2(px):>13} {money2(cas_value(q, px)):>13}')
    tot = sum(cas_value(q, px) for _, _, q, px in rows)
    A(f'{"Portfolio Value":<69} {money2(tot):>66}')
    A('')
    A('MUTUAL FUND UNITS HELD WITH MF/RTA')
    A('No mutual fund folios linked to this PAN.')
    A('')
    A('Note: Market price for debt securities is the last traded price or the valuation price provided by the issuer / NSDL / CDSL. Values are indicative.')
    labels = [
        dict(isin=n1['isin'], security='corporateBond', units=n1['units'], value_minor=vals[n1['isin']],
             coupon_bps=910, face_value_minor=100000, matures_on=iso(n1['mat'])),
        dict(isin=n2['isin'], security='corporateBond', units=1, value_minor=vals[n2['isin']],
             coupon_bps=755, face_value_minor=10000000, matures_on=iso(n2['mat'])),
        dict(isin=tb['isin'], security='government', units=tb['units'], value_minor=vals[tb['isin']],
             matures_on=iso(tb['mat'])),
        dict(isin=sdl['isin'], security='government', units=sdl['units'], value_minor=vals[sdl['isin']],
             coupon_bps=742, maturity_year=2034),
        dict(isin=sgb['isin'], security='goldBond', units=sgb['units'], value_minor=vals[sgb['isin']],
             coupon_bps=250, maturity_year=2028),
    ]
    return dict(id='cas9_02_cdsl_encoded', depository='cdsl', statement_date='2026-11-30',
                equities=4, funds=1, tags=['cdsl', 'encoded_names', 'tbill', 'sdl', 'fvrs1lac', 'sgb_month_year', 'etf_skipped', 'shuffled_rows'],
                text='\n'.join(L) + '\n', holdings=labels)


def cas3_nsdl_equity_only(r):
    """NSDL CAS with only equities and funds (bond named funds and ETFs)."""
    money2 = inr  # NSDL prints Indian digit grouping
    eqs = [(isin_eq(r), n, q, px) for n, q, px in [
        ('RELIANCE INDUSTRIES LIMITED', 50, 129830), ('BAJAJ FINANCE LIMITED', 12, 701545),
        ('MARUTI SUZUKI INDIA LIMITED', 3, 1172040), ('STATE BANK OF INDIA', 150, 80215),
        ('HINDUSTAN UNILEVER LIMITED', 20, 241300), ('SUN PHARMACEUTICAL INDUSTRIES LTD', 35, 174290)]]
    funds = [(isin_mf(r), 'BHARAT BOND ETF - APRIL 2030', 400, 136510),
             (isin_mf(r), 'SBI MAGNUM GILT FUND - DIRECT GROWTH', 950.218, 6744),
             (isin_mf(r), 'KOTAK CORPORATE BOND FUND - DIRECT GROWTH', 61.552, 381240)]
    nm = name(r)
    L = []
    A = L.append
    A('NSDL Consolidated Account Statement')
    A('Statement for the month of October 2026')
    A('Holdings as on 31 October 2026')
    A('')
    A(f'Name: {nm.upper()}')
    A('')
    A('| ISIN | Company Name | Shares | Market Price | Value (Rs.) |')
    A('|---|---|---|---|---|')
    for i, n, q, px in eqs:
        A(f'| {i} | {n} | {q} | {money2(px)} | {money2(q * px)} |')
    A('')
    A('Mutual Fund Units held in demat')
    A('| ISIN | Scheme | Units | NAV | Value (Rs.) |')
    A('|---|---|---|---|---|')
    for i, n, q, nav in funds:
        A(f'| {i} | {n} | {q} | {money2(nav)} | {money2(int(round(q * nav)))} |')
    A('')
    A('No debt securities are held in this account.')
    return dict(id='cas9_03_nsdl_equity_only', depository='nsdl', statement_date='2026-10-31',
                equities=6, funds=3, tags=['nsdl', 'equity_only', 'pipe_columns', 'bond_and_gilt_funds_skipped', 'month_words'],
                text='\n'.join(L) + '\n', holdings=[])


def cas4_cdsl_debt_named_equities(r):
    """CDSL CAS whose equities and ETFs have debt sounding names, plus a tax free bond and an SDL."""
    eqs = [(isin_eq(r), n, q, px) for n, q, px in [
        ('SOVEREIGN PHARMA LIMITED-EQ', 400, 21455), ('GILT EDGE FINVEST LTD-EQ', 1000, 4210),
        ('TREASURY CAPITAL MARKETS LTD-EQ', 250, 11890), ('BONDADA ENGINEERING LIMITED-EQ', 80, 49640),
        ('PERPETUAL TEXTILES LIMITED-EQ', 600, 3315), ('DEBENTURE TRUST SERVICES LTD-EQ', 150, 15060)]]
    etfs = [(isin_mf(r), 'NIPPON INDIA ETF LIQUID BEES', 25, 100000),
            (isin_mf(r), 'EDELWEISS BHARAT BOND ETF APR 2031 (EBBETF0431)', 300, 133205),
            (isin_mf(r), 'NIPPON INDIA ETF GILT 5Y BEES', 900, 5944)]
    tf = dict(isin=isin_ncd(r, '07'), name='8.20% NHAI TAX FREE BONDS 2030 SR-IIA',
              coupon=820, mat=D(2030, 1, 25), fv=100000, units=200, px=107450)
    sdl = dict(isin=isin_sdl(r, '27', 2025), name='7.09% MAHARASHTRA SDL 2037', coupon=709, year=2037,
               units=500, px=10012)
    vals = {h['isin']: cas_value(h['units'], h['px']) for h in (tf, sdl)}
    nm = name(r)
    L = []
    A = L.append
    A('CDSL - Consolidated Account Statement')
    A('Period: 01-Nov-2026 to 30-Nov-2026')
    A('')
    A(f'Account holder: {nm.upper()}')
    A(f'BO ID: 1301{digits(r, 12)}   DP: ICICI SECURITIES LIMITED')
    A('')
    A('Holding Statement as on 30-Nov-2026')
    A('')
    A('Equity Shares')
    A('ISIN | Security Name | Current Bal | Rate | Value')
    for i, n, q, px in eqs:
        A(f'{i} | {n} | {q:.3f} | {money2(px)} | {money2(q * px)}')
    A('')
    A('Exchange Traded Funds')
    A('ISIN | Security Name | Current Bal | Rate | Value')
    for i, n, q, px in etfs:
        A(f'{i} | {n} | {q:.3f} | {money2(px)} | {money2(q * px)}')
    A('')
    A('Bonds / Debentures / Government Securities')
    A('ISIN | Security Name | Coupon | Maturity | Face Value | Current Bal | Rate | Value')
    A(f'{tf["isin"]} | {tf["name"]} | 8.20% | {f_mon(tf["mat"])} | {money2(tf["fv"])} | {tf["units"]:.3f} | {money2(tf["px"])} | {money2(vals[tf["isin"]])}')
    A(f'{sdl["isin"]} | {sdl["name"]} | 7.09% | 2037 | 100.00 | {sdl["units"]:.3f} | {money2(sdl["px"])} | {money2(vals[sdl["isin"]])}')
    A('')
    A('Total value of the account: Rs. ' + money2(sum(q * px for _, _, q, px in eqs + etfs) + sum(vals.values())))
    labels = [
        dict(isin=tf['isin'], security='corporateBond', units=200, value_minor=vals[tf['isin']],
             coupon_bps=820, face_value_minor=100000, matures_on=iso(tf['mat'])),
        dict(isin=sdl['isin'], security='government', units=500, value_minor=vals[sdl['isin']],
             coupon_bps=709, face_value_minor=10000, maturity_year=2037),
    ]
    return dict(id='cas9_04_cdsl_debt_named_equities', depository='cdsl', statement_date='2026-11-30',
                equities=6, funds=3, tags=['cdsl', 'debt_sounding_equity_names', 'bond_gilt_liquid_etfs', 'tax_free_bond', 'sdl', 'pipe_rows'],
                text='\n'.join(L) + '\n', holdings=labels)


def cas5_nsdl_two_accounts_wrapped(r):
    """NSDL CAS with an NSDL and a CDSL account, wrapped description rows, an AT1 perpetual bond."""
    money2 = inr  # NSDL prints Indian digit grouping
    nm = name(r)
    eq1 = (isin_eq(r), 'AXIS BANK LIMITED', 90, 113560)
    eq2 = (isin_eq(r), 'TITAN COMPANY LIMITED', 14, 338025)
    at1 = dict(isin=isin_ncd(r, '08'), l1='7.72% STATE BANK OF INDIA BASEL III', l2='AT1 PERPETUAL BONDS SERIES II (CALL 03-SEP-2031)',
               coupon=772, fv=1000000000, units=1, px=1006500000)
    cb = dict(isin=isin_ncd(r, '07'), l1='8.85% BAJAJ HOUSING FINANCE LIMITED', l2='SECURED NCD SERIES 12 MATURITY 30-JUN-2028',
              coupon=885, mat=D(2028, 6, 30), fv=100000, units=40, px=102010)
    gs = dict(isin=isin_gsec(r, 2024), l1='7.34% GOVERNMENT OF INDIA', l2='GOVERNMENT STOCK 22-APR-2064',
              coupon=734, mat=D(2064, 4, 22), fv=10000, units=1000, px=10380)
    vals = {h['isin']: cas_value(h['units'], h['px']) for h in (at1, cb, gs)}
    L = []
    A = L.append
    A('NATIONAL SECURITIES DEPOSITORY LIMITED')
    A('CONSOLIDATED ACCOUNT STATEMENT')
    A('Statement for the period from 1st November 2026 to 30th November 2026')
    A('')
    A(f'Sole holder: {nm.upper()}')
    A('')
    A('ACCOUNT 1 : NSDL DEMAT ACCOUNT')
    A(f'DP: HDFC BANK LIMITED   DP ID: IN30{digits(r, 4)}   CLIENT ID: {digits(r, 8)}')
    A('Equities')
    A('ISIN           Security Name                          Quantity      Price (Rs.)      Value (Rs.)')
    for i, n, q, px in (eq1,):
        A(f'{i}   {n:<38} {q:>8}  {money2(px):>14}  {money2(q * px):>14}')
    A('Bonds')
    A('ISIN           Security Name                          Quantity      Price (Rs.)      Value (Rs.)')
    A(f'{at1["isin"]}   {at1["l1"]:<38} {at1["units"]:>8}  {money2(at1["px"]):>14}  {money2(vals[at1["isin"]]):>14}')
    A(f'               {at1["l2"]}')
    A(f'               Coupon {at1["coupon"] / 100:.2f}% | Face value Rs. {money2(at1["fv"])} | No fixed maturity')
    A(f'{gs["isin"]}   {gs["l1"]:<38} {gs["units"]:>8}  {money2(gs["px"]):>14}  {money2(vals[gs["isin"]]):>14}')
    A(f'               {gs["l2"]}')
    A(f'               Coupon {gs["coupon"] / 100:.2f}% | Face value Rs. {money2(gs["fv"])}')
    A('')
    A('ACCOUNT 2 : CDSL DEMAT ACCOUNT')
    A(f'DP: KOTAK SECURITIES LIMITED   BO ID: 1203{digits(r, 12)}')
    A('Equities')
    A('ISIN           Security Name                          Quantity      Price (Rs.)      Value (Rs.)')
    A(f'{eq2[0]}   {eq2[1]:<38} {eq2[2]:>8}  {money2(eq2[3]):>14}  {money2(eq2[2] * eq2[3]):>14}')
    A('Bonds')
    A('ISIN           Security Name                          Quantity      Price (Rs.)      Value (Rs.)')
    A(f'{cb["isin"]}   {cb["l1"]:<38} {cb["units"]:>8}  {money2(cb["px"]):>14}  {money2(vals[cb["isin"]]):>14}')
    A(f'               {cb["l2"]}')
    A(f'               Coupon {cb["coupon"] / 100:.2f}% | Face value Rs. {money2(cb["fv"])}')
    A('')
    A('Mutual Fund Folios: none')
    labels = [
        dict(isin=at1['isin'], security='corporateBond', units=1, value_minor=vals[at1['isin']],
             coupon_bps=772, face_value_minor=at1['fv'], perpetual=True),
        dict(isin=gs['isin'], security='government', units=1000, value_minor=vals[gs['isin']],
             coupon_bps=734, face_value_minor=10000, matures_on=iso(gs['mat'])),
        dict(isin=cb['isin'], security='corporateBond', units=40, value_minor=vals[cb['isin']],
             coupon_bps=885, face_value_minor=100000, matures_on=iso(cb['mat'])),
    ]
    return dict(id='cas9_05_nsdl_two_accounts_wrapped', depository='nsdl', statement_date='2026-11-30',
                equities=2, funds=0, tags=['nsdl', 'two_demat_accounts', 'wrapped_rows', 'perpetual', 'call_date', 'ordinal_period'],
                text='\n'.join(L) + '\n', holdings=labels)


def cas6_cdsl_pledge_transactions(r):
    """CDSL CAS with pledged and locked-in balances and a transactions section after holdings."""
    nm = name(r)
    eqs = [(isin_eq(r), n, q, px) for n, q, px in [
        ('WIPRO LIMITED-EQ', 200, 24510), ('COAL INDIA LTD-EQ', 180, 38870), ('DLF LIMITED-EQ', 75, 79415)]]
    pb = dict(isin=isin_ncd(r, '07'), name='9.50 IIFL FINANCE NCD 21NV28 FVRS1000', coupon=950, mat=D(2028, 11, 21),
              fv=100000, cur=150, free=50, pledge=100, px=100710)
    lk = dict(isin=isin_ncd(r, '07'), name='9.75 INDIABULLS HOUSING NCD 30SP29 FVRS1000', coupon=975, mat=D(2029, 9, 30),
              fv=100000, cur=60, free=0, pledge=0, lock=60, px=99850)
    sgb = dict(isin=isin_check('IN0020190' + digits(r, 2)), name='2.50% GOLDBONDS2027 SR-IX', coupon=250, year=2027,
               cur=20, free=20, pledge=0, px=1288500)
    sold = dict(isin=isin_ncd(r, '08'), name='8.40 NHPC BOND 27JN26 FVRS10LAC')
    vals = {h['isin']: cas_value(h['cur'], h['px']) for h in (pb, lk, sgb)}
    bo = f'1204{digits(r, 12)}'
    L = []
    A = L.append
    A('CDSL CONSOLIDATED ACCOUNT STATEMENT')
    A('FOR THE PERIOD 01-OCT-2026 TO 31-OCT-2026')
    A('')
    A(f'NAME: {nm.upper()}   BO ID: {bo}   DP: ANGEL ONE LIMITED')
    A('')
    A('HOLDINGS AS ON 31-OCT-2026')
    A('ISIN          SECURITY                                       CURR BAL   FREE BAL   PLEDGE BAL  LOCK-IN BAL  RATE        VALUE')
    for i, n, q, px in eqs:
        A(f'{i}  {n:<46} {q:>9.3f} {q:>10.3f} {0:>11.3f} {0:>12.3f} {money2(px):>10} {money2(q * px):>12}')
    for h in (pb, lk, sgb):
        A(f'{h["isin"]}  {h["name"]:<46} {h["cur"]:>9.3f} {h["free"]:>10.3f} {h["pledge"]:>11.3f} {h.get("lock", 0):>12.3f} {money2(h["px"]):>10} {money2(vals[h["isin"]]):>12}')
    A('')
    A('TRANSACTIONS DURING THE PERIOD')
    A('DATE         ISIN          SECURITY                              DESCRIPTION                    DEBIT     CREDIT    BALANCE')
    A(f'08-OCT-2026  {sold["isin"]}  {sold["name"]:<37} REDEMPTION                     2.000     -         0.000')
    A(f'14-OCT-2026  {pb["isin"]}  {pb["name"]:<37} PLEDGE CREATED (BROKER MTF)    -         -         150.000')
    A(f'21-OCT-2026  {eqs[0][0]}  {eqs[0][1]:<37} BUY / MARKET                   -         50.000    200.000')
    A('')
    A('Pledged and locked-in balances are included in the current balance.')
    labels = [
        dict(isin=pb['isin'], security='corporateBond', units=150, value_minor=vals[pb['isin']],
             coupon_bps=950, face_value_minor=100000, matures_on=iso(pb['mat'])),
        dict(isin=lk['isin'], security='corporateBond', units=60, value_minor=vals[lk['isin']],
             coupon_bps=975, face_value_minor=100000, matures_on=iso(lk['mat'])),
        dict(isin=sgb['isin'], security='goldBond', units=20, value_minor=vals[sgb['isin']],
             coupon_bps=250, maturity_year=2027),
    ]
    return dict(id='cas9_06_cdsl_pledge_transactions', depository='cdsl', statement_date='2026-10-31',
                equities=3, funds=0, tags=['cdsl', 'pledged_balance', 'lock_in_balance', 'transactions_after_holdings', 'redeemed_bond_nil', 'all_caps'],
                text='\n'.join(L) + '\n', holdings=labels)


# ==========================================================================
# main
# ==========================================================================

def build(registry, prefix, rng):
    out = []
    for source, fn, n in registry:
        for _ in range(n):
            c = fn(rng)
            assert c['source'] == source, (fn.__name__, c['source'])
            c['_tpl'] = fn.__name__
            out.append(c)
    rng.shuffle(out)
    for k, c in enumerate(out, 1):
        c['id'] = f'{prefix}-{k:03d}'
        fix = LABEL_FIXES.get(c['_tpl'])
        if fix and c['expect'] is not None:
            c['expect'] = fix(c['expect'])
    return out


def strip(c):
    d = {k: c[k] for k in ('id', 'source', 'country', 'from', 'subject', 'body',
                           'received_at', 'tags', 'expect')}
    d['template'] = c['_tpl']
    return d


def main():
    meta = dict(generator='tool/gen_fresh_heldout_9.py', seed=SEED,
                note='Ninth fresh held-out batch. Frozen before the first run. '
                     'Do not tune the readers against it. All people, numbers '
                     'and holdings are made up. Labels describe only what each '
                     "mail's own words say.")
    ins = build(INS_POS + INS_NEG, 'ins9', random.Random(SEED + 1))
    dep = build(DEP_POS + DEP_NEG, 'dep9', random.Random(SEED + 2))
    os.makedirs(f'{OUT}/cas', exist_ok=True)
    with open(f'{OUT}/insurance.json', 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, cases=[strip(c) for c in ins]), f, indent=1, ensure_ascii=False)
        f.write('\n')
    with open(f'{OUT}/deposit.json', 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, cases=[strip(c) for c in dep]), f, indent=1, ensure_ascii=False)
        f.write('\n')
    rc = random.Random(SEED + 3)
    samples = []
    for g in (cas1_nsdl_sections, cas2_cdsl_encoded, cas3_nsdl_equity_only,
              cas4_cdsl_debt_named_equities, cas5_nsdl_two_accounts_wrapped,
              cas6_cdsl_pledge_transactions):
        s = g(rc)
        fn = f'cas/{s["id"]}.txt'
        with open(f'{OUT}/{fn}', 'w', encoding='utf-8') as f:
            f.write(s.pop('text'))
        s['file'] = fn
        samples.append(s)
    with open(f'{OUT}/cas_labels.json', 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, samples=samples), f, indent=1, ensure_ascii=False)
        f.write('\n')
    pos_i = sum(1 for c in ins if c['expect'])
    pos_d = sum(1 for c in dep if c['expect'])
    print(f'insurance: {pos_i} positives, {len(ins) - pos_i} negatives')
    print(f'deposit:   {pos_d} positives, {len(dep) - pos_d} negatives')
    print(f'cas:       {len(samples)} statements, '
          f'{sum(len(s["holdings"]) for s in samples)} debt holdings')


if __name__ == '__main__':
    main()
