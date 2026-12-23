#!/usr/bin/env python3
"""Tenth fresh held-out corpus for the wealth/insurance mail readers.

Writes test/fixtures/fresh_heldout_10/{insurance.json, deposit.json,
cas_labels.json, cas/*.txt}.

Written without reading the readers, their tests, any earlier held-out
generator or any held-out fixture text (only the label field names and enum
wire values were taken from batch 9's labels and harness). New seed, new
wording. Every person, policy, deposit, account and number is made up.

Batch 10 leans on the shapes real inboxes are full of and earlier batches
under-weighted: one-line SMS-style alerts (Indian public sector banks with
TDR / STDR / TD A/c wording, often bilingual Hindi-English; LIC), automated
acknowledgements and out-of-office replies from insurer staff, OTP and
verification mails from insurers and banks, surrender and maturity payouts of
life policies, UAE motor insurance, employer group health, plus clean routine
mails and hard negatives that share the words (premium, claim, policy,
renewal, deposit, maturity) without being an insurance or FD event.

Labels describe only what each mail's own words say (batch 5 to 9 label
decisions kept; see test/accuracy/fresh_heldout_10_test.dart).

Run: python3 tool/gen_fresh_heldout_10.py
"""

import json
import os
import random
from datetime import date, timedelta

SEED = 100261223
GEN = "tool/gen_fresh_heldout_10.py"
OUT = os.path.join(os.path.dirname(__file__), "..", "test", "fixtures", "fresh_heldout_10")

# Label errors found after the first run are fixed here (mail text is never
# changed). Key: case id; value: dict of expect keys to set (None removes).
LABEL_FIXES = {}

r = random.Random(SEED)

MON = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
MONTH = ["January", "February", "March", "April", "May", "June", "July", "August",
         "September", "October", "November", "December"]

IN_FIRST = ["Arjun", "Kavya", "Rohan", "Meera", "Vikram", "Ananya", "Siddharth", "Priyanka",
            "Rahul", "Deepa", "Karthik", "Neha", "Aditya", "Lakshmi", "Manoj", "Shreya",
            "Harish", "Pooja", "Naveen", "Divya", "Gautam", "Ritu", "Sanjay", "Anjali",
            "Varun", "Swati", "Abhishek", "Nandini", "Prakash", "Sneha"]
IN_LAST = ["Iyer", "Menon", "Sharma", "Nair", "Reddy", "Kulkarni", "Bose", "Pillai", "Gupta",
           "Rao", "Shetty", "Joshi", "Banerjee", "Chauhan", "Varghese", "Thomas", "Kapoor",
           "Desai", "Agarwal", "Mehta", "Kamath", "Saxena", "Bhat", "Mishra", "George"]
AE_PEOPLE = ["Fatima Al Mansoori", "Omar Haddad", "Aisha Rahman", "Mohammed Al Suwaidi",
             "Grace Santos", "Imran Qureshi", "Sarah Collins", "Rania Khalil", "Joseph DSouza",
             "Hamdan Al Ketbi", "Maria Fernandes", "Yusuf Patel", "Daniel Okafor", "Leila Nasser",
             "Ravi Chandran", "Noura Al Hammadi", "Tom Whitfield", "Ahmed Siddiqui",
             "Hessa Al Falasi", "Kiran Pillai", "Elena Petrova", "Bilal Akhtar", "Anne Mathew"]
CARS = [("Toyota", "Corolla"), ("Nissan", "Patrol"), ("Honda", "Accord"), ("Kia", "Seltos"),
        ("Hyundai", "Tucson"), ("Mitsubishi", "Pajero"), ("Toyota", "Land Cruiser"),
        ("Mazda", "CX-5"), ("Chevrolet", "Captiva"), ("Lexus", "ES 350"), ("MG", "ZS"),
        ("Tesla", "Model 3")]
IN_CARS = [("Maruti Suzuki", "Baleno"), ("Hyundai", "Creta"), ("Tata", "Nexon"),
           ("Mahindra", "XUV700"), ("Honda", "City"), ("Kia", "Sonet"), ("Toyota", "Innova Crysta")]
EMIRATES = ["Dubai", "Abu Dhabi", "Sharjah", "Ajman", "RAK"]
IN_STATES = ["MH 02", "KA 03", "TN 09", "DL 8C", "KL 07", "TS 09", "GJ 01", "HR 26"]


def in_name():
    return f"{r.choice(IN_FIRST)} {r.choice(IN_LAST)}"


def ae_name():
    return r.choice(AE_PEOPLE)


def first(n):
    return n.split()[0]


# --------------------------------------------------------------- formatting
def ind_group(n):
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
    return ",".join(parts) + "," + tail


def west_group(n):
    return f"{n:,}"


def inr(minor, st=None):
    """Rupee amount in one of the shapes Indian senders print."""
    st = st or r.choice(["Rs.", "Rs ", "Rs. ", "INR ", "₹", "₹ ", "Rs.-", "₹-"])
    rup, p = divmod(minor, 100)
    g = ind_group(rup)
    dec = f"{g}.{p:02d}"
    if st == "Rs.":
        return f"Rs.{dec}"
    if st == "Rs ":
        return f"Rs {g}" if p == 0 else f"Rs {dec}"
    if st == "Rs. ":
        return f"Rs. {dec}"
    if st == "INR ":
        return f"INR {dec}"
    if st == "₹":
        return f"₹{g}" if p == 0 else f"₹{dec}"
    if st == "₹ ":
        return f"₹ {dec}"
    if st == "Rs.-":
        return f"Rs.{g}/-" if p == 0 else f"Rs.{dec}"
    if st == "₹-":
        return f"₹{g}/-" if p == 0 else f"₹{dec}"
    raise ValueError(st)


def aed(minor, st=None):
    st = st or r.choice(["AED ", "AED", "Dhs.", "post", "AED0"])
    w, f = divmod(minor, 100)
    g = west_group(w)
    dec = f"{g}.{f:02d}"
    if st == "AED ":
        return f"AED {dec}"
    if st == "AED":
        return f"AED{dec}"
    if st == "Dhs.":
        return f"Dhs. {dec}"
    if st == "post":
        return f"{dec} AED"
    if st == "AED0":
        return f"AED {g}" if f == 0 else f"AED {dec}"
    raise ValueError(st)


def usd(minor):
    w, f = divmod(minor, 100)
    return r.choice([f"USD {west_group(w)}.{f:02d}", f"US$ {west_group(w)}.{f:02d}"])


def money(cur, minor, st=None):
    if cur == "INR":
        return inr(minor, st)
    if cur == "AED":
        return aed(minor, st)
    return usd(minor)


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return f"{n}th"
    return f"{n}{ {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th') }"


def dfmt(d, st=None):
    st = st or r.choice(["d/m/Y", "d-m-Y", "d-M-Y", "d M Y", "d MM Y", "MM d, Y", "M d, Y",
                         "d.m.Y", "ord", "dMY"])
    if st == "d/m/Y":
        return f"{d.day:02d}/{d.month:02d}/{d.year}"
    if st == "d-m-Y":
        return f"{d.day:02d}-{d.month:02d}-{d.year}"
    if st == "d.m.Y":
        return f"{d.day:02d}.{d.month:02d}.{d.year}"
    if st == "d-M-Y":
        return f"{d.day:02d}-{MON[d.month - 1]}-{d.year}"
    if st == "d-MU-Y":
        return f"{d.day:02d}-{MON[d.month - 1].upper()}-{d.year}"
    if st == "d M Y":
        return f"{d.day} {MON[d.month - 1]} {d.year}"
    if st == "d MM Y":
        return f"{d.day} {MONTH[d.month - 1]} {d.year}"
    if st == "MM d, Y":
        return f"{MONTH[d.month - 1]} {d.day}, {d.year}"
    if st == "M d, Y":
        return f"{MON[d.month - 1]} {d.day}, {d.year}"
    if st == "ord":
        return f"{ordinal(d.day)} {MONTH[d.month - 1]} {d.year}"
    if st == "dMY":
        return f"{d.day:02d}{MON[d.month - 1].upper()}{d.year}"
    if st == "d-m-y":
        return f"{d.day:02d}-{d.month:02d}-{d.year % 100:02d}"
    if st == "d/m/y":
        return f"{d.day:02d}/{d.month:02d}/{d.year % 100:02d}"
    if st == "d-MU-y":
        return f"{d.day:02d}-{MON[d.month - 1].upper()}-{d.year % 100:02d}"
    if st == "Y-m-d":
        return d.isoformat()
    raise ValueError(st)


def sms_date(d):
    return dfmt(d, r.choice(["d-m-y", "d/m/y", "d-MU-y", "d-m-Y", "d/m/Y", "d-MU-Y"]))


def iso(d):
    return d.isoformat()


def last4(s):
    a = [c for c in s.upper() if c.isalnum()]
    return "".join(a[-4:])


def digits(n):
    return "".join(r.choice("0123456789") for _ in range(n))


def nz_digits(n):
    return r.choice("123456789") + digits(n - 1)


def masked(num, keep=4, ch="X", total=None):
    total = total or len(num)
    return ch * (total - keep) + num[-keep:]


def amt(lo, hi, paise=0.4, step=1):
    """Minor units: whole between lo and hi (major), sometimes with paise."""
    v = r.randrange(lo, hi, step) * 100
    if r.random() < paise:
        v += r.randint(1, 99)
    return v


def add_months(d, m):
    y, mo = divmod(d.month - 1 + m, 12)
    y += d.year
    mo += 1
    day = min(d.day, [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mo - 1])
    return date(y, mo, day)


def recv_day(lo=1, hi=22):
    return date(2026, 12, r.randint(lo, hi))


def stamp(d, country):
    tz = "+05:30" if country == "IN" else "+04:00"
    return f"{d.isoformat()}T{r.randint(6, 22):02d}:{r.randint(0, 59):02d}:00{tz}"


def ref(prefix="", n=8):
    return prefix + nz_digits(n)


# ------------------------------------------------------------- case builder
def ins_expect(kind, insurer, aliases, **kw):
    e = {"kind": kind, "insurer": insurer, "insurer_aliases": aliases}
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    # Currency is labelled only with a labelled premium, sum insured or
    # claim amount (batch 7 rule).
    if not any(k in e for k in ("premium_minor", "sum_insured_minor", "claim_amount_minor")):
        e.pop("currency", None)
    return e


def dep_expect(kind, bank, aliases, **kw):
    e = {"kind": kind, "bank": bank, "bank_aliases": aliases}
    for k, v in kw.items():
        if v is not None:
            e[k] = v
    return e


def case(country, frm, subject, body, recv, tags, expect, source=None):
    return {
        "country": country,
        "from": frm,
        "subject": subject,
        "body": body.strip("\n") + "\n",
        "received_at": stamp(recv, country),
        "tags": tags,
        "expect": expect,
        "source": source,
    }


# =================================================================
# Insurance positives
# =================================================================
LIC = ("Life Insurance Corporation of India", ["lic", "life insurance corporation"])


def ren_lic_sms(bilingual):
    rd = recv_day()
    due = rd + timedelta(days=r.randint(6, 30))
    prem = amt(4200, 48000, paise=0.5)
    pol = nz_digits(9)
    shown = pol if r.random() < 0.5 else masked(pol, 4, "X", 9)
    name = in_name()
    a = inr(prem, r.choice(["Rs.", "Rs. "]))
    dd = sms_date(due)
    if bilingual:
        body = (f"प्रिय पॉलिसीधारक, आपकी पॉलिसी सं. {shown} का प्रीमियम {a} दिनांक {dd} को देय है। "
                f"Dear Policyholder, premium of {a} under Policy No. {shown} is due on {dd}. "
                f"Pay via LIC PayDirect app or licindia.in. Ignore if paid. -LIC of India")
        tags = ["lic", "sms_style", "bilingual_hindi"]
    else:
        body = (f"Dear {first(name)}, Premium {a} for Pol No {shown} due on {dd}. "
                f"Pay online through LIC PayDirect / UPI / net banking. Kindly ignore if already paid. -LIC")
        tags = ["lic", "sms_style"]
    return case("IN", "LIC of India <alerts@licindia-mail.in>",
                r.choice(["Premium Due Intimation", "LIC Premium Reminder", "Premium due"]),
                body, rd, tags,
                ins_expect("renewal_due", *LIC, renews_on=iso(due), premium_minor=prem,
                           currency="INR", policy_last4=last4(pol)))


def ren_star_health():
    rd = recv_day()
    exp = rd + timedelta(days=r.randint(12, 40))
    si = r.choice([300000, 500000, 750000, 1000000]) * 100
    prem = amt(11000, 38000)
    bonus = si // 5
    pol = f"P/{nz_digits(6)}/01/2027/{digits(6)}"
    name = in_name()
    body = f"""Dear {name},

Your Star Health policy is due for renewal. Renew before the expiry date so that your waiting periods and cumulative bonus carry forward.

Policy Number      : {pol}
Product            : Family Health Optima Insurance Plan
Policy Expiry Date : {dfmt(exp, 'd/m/Y')}
Sum Insured        : {inr(si, 'Rs. ')}
Cumulative Bonus   : {inr(bonus, 'Rs. ')}
Renewal Premium (incl. GST) : {inr(prem, 'Rs. ')}
Insured Members    : Self, Spouse, Son

Renew in two minutes on the Star Health app or at any branch. If you have already renewed, please ignore this mail.

Warm regards,
Star Health and Allied Insurance Co. Ltd.
"""
    return case("IN", "Star Health Renewals <renewals@starhealth-notify.in>",
                f"Renewal reminder: your health insurance policy expires on {dfmt(exp, 'd-M-Y')}",
                body, rd, ["health", "table", "bonus_distractor"],
                ins_expect("renewal_due", "Star Health and Allied Insurance Co. Ltd.",
                           ["star health"], policy_kind="health", renews_on=iso(exp),
                           premium_minor=prem, currency="INR", sum_insured_minor=si,
                           policy_last4=last4(pol)))


UAE_MOTOR_INS = [
    ("Orient Insurance PJSC", ["orient insurance", "orient"], "motor.renewals@orient-ins-mail.ae", "OIC"),
    ("Al Wathba National Insurance Company PJSC", ["al wathba", "wathba"], "renewals@awnic-notify.ae", "AWN"),
    ("Dubai Insurance Company PSC", ["dubai insurance"], "motor@dubins-mail.ae", "DIC"),
    ("RAK Insurance", ["rak insurance", "rakinsurance"], "noreply@rakinsurance-mail.ae", "RAKI"),
    ("Insurance House PSC", ["insurance house"], "motor@ih-notify.ae", "IH"),
    ("Union Insurance Company PJSC", ["union insurance"], "policy@unionins-mail.ae", "UIC"),
    ("Al Sagr National Insurance Company", ["al sagr", "alsagr"], "sms@alsagr-notify.ae", "ASNIC"),
    ("Fidelity United Insurance Company PSC", ["fidelity united"], "payments@fidelityunited-mail.ae", "FU"),
    ("Emirates Insurance Company PSC", ["emirates insurance"], "motor@eminsco-mail.ae", "EIC"),
    ("Tokio Marine & Nichido Fire Insurance Co. Ltd. (Middle East)", ["tokio marine"], "uae@tokiomarine-mail.ae", "TM"),
]


def plate():
    return f"{r.choice(EMIRATES)} {r.choice('ABCDEFGHIJKLMNOPQRSTUVWXYZ')} {r.randint(10000, 99999)}"


def ren_uae_motor(ins):
    insurer, aliases, mail, code = ins
    rd = recv_day()
    exp = rd + timedelta(days=r.randint(10, 35))
    base = amt(1100, 4200)
    vat = round(base * 0.05)
    total = base + vat
    si = r.randrange(35000, 180000, 500) * 100
    pol = f"P/{r.randint(1, 9):02d}/{code}/2026/{digits(5)}"
    mk, md = r.choice(CARS)
    name = ae_name()
    si_line = (f"Sum Insured: {aed(si, 'AED ')}" if r.random() < 0.6
               else f"Vehicle value: {aed(si, 'AED ')}")
    labelled_si = si if si_line.startswith("Sum Insured") else None
    body = f"""Dear {name},

Your Motor Insurance policy {pol} for {mk} {md} (Plate: {plate()}) will expire on {dfmt(exp, r.choice(['d/m/Y', 'd M Y', 'd-M-Y']))}.
Renewing before expiry avoids a gap in cover and any delay with your RTA registration renewal.

Your renewal quote
Cover: Comprehensive, agency repair
{si_line}
Premium: {aed(base, 'AED ')}
VAT (5%): {aed(vat, 'AED ')}
Total payable: {aed(total, 'AED ')}

Reply to this mail or call us to renew. Kindly ignore if you have already renewed.

Regards,
Motor Renewals Team
{insurer}
"""
    return case("AE", f"{insurer.split(' (')[0]} <{mail}>",
                f"Motor policy renewal - {mk} {md}", body, rd,
                ["uae", "motor", "vat_total"] + (["si_words"] if labelled_si else ["vehicle_value"]),
                ins_expect("renewal_due", insurer, aliases, policy_kind="motor",
                           renews_on=iso(exp), premium_minor=total, currency="AED",
                           sum_insured_minor=labelled_si, policy_last4=last4(pol)))


def ren_icici_lombard_car():
    rd = recv_day()
    exp = rd + timedelta(days=r.randint(8, 30))
    prem = amt(7800, 26000)
    idv = r.randrange(300000, 1200000, 1000) * 100
    pol = f"3001/{nz_digits(9)}/{digits(2)}/000"
    mk, md = r.choice(IN_CARS)
    reg = f"{r.choice(IN_STATES)} {r.choice(['AB', 'CK', 'MX', 'EZ'])} {r.randint(1000, 9999)}"
    body = f"""Hi {first(in_name())},

Your car insurance for {mk} {md} ({reg}) expires on {dfmt(exp, 'd M Y')}.

Policy no: {pol}
Renewal premium: {inr(prem, '₹')} (incl. GST)
IDV: {inr(idv, '₹')}
No Claim Bonus: 35% retained

Renew now and drive worry free. Driving without valid insurance is punishable under the Motor Vehicles Act.

Team ICICI Lombard
ICICI Lombard General Insurance Company Limited
"""
    return case("IN", "ICICI Lombard <customersupport@icicilombard-mail.in>",
                "Your car insurance is expiring soon", body, rd, ["motor", "idv_bare"],
                ins_expect("renewal_due", "ICICI Lombard General Insurance Company Limited",
                           ["icici lombard"], policy_kind="motor", renews_on=iso(exp),
                           premium_minor=prem, currency="INR", policy_last4=last4(pol)))


def ren_hdfc_life_grace():
    rd = recv_day(8, 22)
    due = rd - timedelta(days=r.randint(5, 25))
    grace_end = due + timedelta(days=30)
    prem = amt(9000, 42000, paise=0.6)
    pol = nz_digits(8)
    body = f"""Dear {in_name()},

This is to remind you that the premium of {inr(prem, '₹ ')} for your HDFC Life Click 2 Protect Super, a term insurance plan, policy no. {pol}, was due on {dfmt(due, 'd/m/Y')} and has not been received yet.

Your cover continues during the grace period, which ends on {dfmt(grace_end, 'd/m/Y')}. Please pay before then to keep your family protected.

Pay through the HDFC Life app, net banking or UPI.

Regards,
HDFC Life Insurance Company Limited
"""
    return case("IN", "HDFC Life <service@hdfclife-notify.in>",
                f"Grace period reminder for policy {pol}", body, rd, ["life", "term", "grace"],
                ins_expect("renewal_due", "HDFC Life Insurance Company Limited",
                           ["hdfc life"], policy_kind="life_term", renews_on=iso(due),
                           premium_minor=prem, currency="INR", policy_last4=last4(pol)))


def ren_kotak_lapse_revival():
    rd = recv_day()
    due = rd - timedelta(days=r.randint(40, 120))
    pol = nz_digits(8)
    body = f"""Dear {in_name()},

We regret to inform you that your term plan, Kotak e-Term, policy number {pol}, has lapsed as the premium due on {dfmt(due, 'd-M-Y')} was not paid within the grace period.

The good news: you can revive the policy within five years from the date of the first unpaid premium by paying all due premiums with interest, subject to a good health declaration.

Write to us or visit the nearest branch to revive your policy.

Kotak Mahindra Life Insurance Company Ltd.
"""
    return case("IN", "Kotak Life <care@kotaklife-mail.in>",
                "Your policy has lapsed - revive it today", body, rd, ["life", "term", "lapse_revival"],
                ins_expect("renewal_due", "Kotak Mahindra Life Insurance Company Ltd.",
                           ["kotak life", "kotak mahindra life", "kotak"], policy_kind="life_term",
                           policy_last4=last4(pol), kind_alt="policy_ended"))


def ren_broker_dekho():
    rd = recv_day()
    exp = rd + timedelta(days=r.randint(10, 30))
    prem = amt(14000, 32000)
    a1, a2 = prem + amt(900, 4000), prem - amt(300, 2000)
    pol = nz_digits(8)
    name = in_name()
    body = f"""Hi {first(name)},

Your health insurance policy with Care Health Insurance (policy {pol}) expires on {dfmt(exp, 'M d, Y')}.

Renew with Care Health: {inr(prem, '₹')}
Or compare and switch at renewal:
- Niva Bupa ReAssure 2.0: {inr(a1, '₹')}
- Aditya Birla Activ One: {inr(a2, '₹')}

Your waiting periods carry over if you port. Our advisor can help you decide.

Team InsuranceDekho
(InsuranceDekho is an insurance broker. Insurance is the subject matter of solicitation.)
"""
    return case("IN", "InsuranceDekho <renewals@insurancedekho-mail.in>",
                "Renewal due: your Care Health policy", body, rd, ["health", "broker", "other_prices"],
                ins_expect("renewal_due", "Care Health Insurance Limited", ["care health"],
                           policy_kind="health", renews_on=iso(exp), premium_minor=prem,
                           currency="INR", policy_last4=last4(pol)))


def ren_uae_individual_health(which):
    rd = recv_day()
    exp = date(2026, 12, 31) if rd.day < 20 else date(2027, 1, r.randint(5, 20))
    prem = amt(2100, 9800, paise=0.5)
    insurer, aliases, mail = which
    pol = f"IMP-{r.randint(10, 99)}-{nz_digits(7)}"
    body = f"""Dear {ae_name()},

Your Individual Medical Insurance policy {pol} expires on {dfmt(exp, 'd MM Y')}.

As health cover is mandatory for residents of Dubai, please renew before expiry so that there is no break in cover and no fine on your visa file.

Plan: Enhanced, Network RN2
Annual premium on renewal: {aed(prem, 'AED ')} (VAT inclusive)

To renew, reply to this mail with your updated Emirates ID copy, or pay through the link we will send once you confirm.

Kind regards,
Health Renewals
{insurer}
"""
    return case("AE", f"{insurer} <{mail}>", "Medical insurance renewal", body, rd,
                ["uae", "health", "medical_insurance"],
                ins_expect("renewal_due", insurer, aliases, policy_kind="health",
                           renews_on=iso(exp), premium_minor=prem, currency="AED",
                           policy_last4=last4(pol)))


def ren_uae_home():
    rd = recv_day()
    exp = rd + timedelta(days=r.randint(14, 40))
    si = r.randrange(50000, 250000, 5000) * 100
    prem = amt(350, 1400)
    pol = f"HCP/{nz_digits(6)}/26"
    body = f"""Dear {ae_name()},

Your Home Contents and Personal Belongings insurance is up for renewal on {dfmt(exp, 'd-M-Y')}.

Policy No.: {pol}
Sum Insured (Contents): {aed(si, 'AED ')}
Renewal premium: {aed(prem, 'AED ')} including VAT

Nothing to do if your details are unchanged: just pay the renewal premium through the link in your customer portal before the renewal date.

Tokio Marine & Nichido Fire Insurance Co. Ltd. (Middle East)
"""
    return case("AE", "Tokio Marine Middle East <uae@tokiomarine-mail.ae>",
                "Your home insurance renewal", body, rd, ["uae", "home", "si_words"],
                ins_expect("renewal_due", "Tokio Marine & Nichido Fire Insurance Co. Ltd. (Middle East)",
                           ["tokio marine"], policy_kind="home", renews_on=iso(exp),
                           premium_minor=prem, currency="AED", sum_insured_minor=si,
                           policy_last4=last4(pol)))


def ren_tata_aig_travel():
    rd = recv_day()
    exp = rd + timedelta(days=r.randint(7, 25))
    prem = amt(6500, 14000)
    pol = f"{nz_digits(10)}"
    body = f"""Dear {in_name()},

Your annual multi-trip travel insurance policy {pol} ends on {dfmt(exp, 'd/m/Y')}.

Keep travelling covered: renew for another year at {inr(prem, 'INR ')} (inclusive of GST), the same cover of USD 250,000 per trip for medical expenses.

Regards,
Tata AIG General Insurance Company Limited
"""
    return case("IN", "Tata AIG <noreply@tataaig-mail.in>", "Travel policy renewal reminder", body, rd,
                ["travel", "annual_multi_trip", "usd_limit"],
                ins_expect("renewal_due", "Tata AIG General Insurance Company Limited",
                           ["tata aig"], policy_kind="travel", renews_on=iso(exp),
                           premium_minor=prem, currency="INR", policy_last4=last4(pol)))


def ren_niva_autorenew():
    rd = recv_day()
    ren = rd + timedelta(days=r.randint(8, 25))
    charge = ren - timedelta(days=3)
    prem = amt(12000, 36000)
    pol = nz_digits(14)
    card = digits(4)
    body = f"""Dear {in_name()},

Your Niva Bupa health insurance policy {pol} is set to auto-renew on {dfmt(ren, 'd M Y')}.

We will charge {inr(prem, 'Rs. ')} to your card ending {card} on {dfmt(charge, 'd M Y')}. Make sure the card has enough limit.

Want to change your plan, add a member or stop the auto-renewal? Do it on the Niva Bupa app before {dfmt(charge, 'd M Y')}.

Niva Bupa Health Insurance Company Limited
"""
    return case("IN", "Niva Bupa <care@nivabupa-mail.in>", "Auto-renewal scheduled for your policy",
                body, rd, ["health", "auto_renew", "card_last4_distractor"],
                ins_expect("renewal_due", "Niva Bupa Health Insurance Company Limited",
                           ["niva bupa"], policy_kind="health", renews_on=iso(ren),
                           premium_minor=prem, currency="INR", policy_last4=last4(pol)))


def ren_sbi_life_short():
    rd = recv_day()
    due = rd + timedelta(days=r.randint(5, 28))
    prem = amt(10000, 100000, paise=0.3, step=500)
    pol = f"{r.randint(1, 9)}{r.choice('FHJK')}{nz_digits(9)}"
    body = (f"Premium Due Reminder | Policy No: {pol} | Plan: SBI Life - Smart Platina Assure | "
            f"Due Date: {dfmt(due, 'd-m-Y')} | Amount: {inr(prem, 'Rs.')} | "
            f"Pay via YONO, SBI Life app or any SBI branch. -SBI Life Insurance Co. Ltd.")
    return case("IN", "SBI Life <info@sbilife-mail.in>", "Premium Due Reminder", body, rd,
                ["life", "sms_style", "pipe_fields"],
                ins_expect("renewal_due", "SBI Life Insurance Co. Ltd.", ["sbi life"],
                           renews_on=iso(due), premium_minor=prem, currency="INR",
                           policy_last4=last4(pol)))


def ren_uae_motor_sms():
    rd = recv_day()
    exp = rd + timedelta(days=r.randint(5, 20))
    prem = amt(900, 2600)
    pol = digits(8)
    body = (f"Al Sagr Insurance: Your motor policy ending {pol[-4:]} expires on {dfmt(exp, 'd/m/Y')}. "
            f"Renew online in 2 minutes. Renewal premium {aed(prem, 'AED ')} incl. VAT. "
            f"Call 800 72 47 for help.")
    return case("AE", "Al Sagr National Insurance <sms@alsagr-notify.ae>", "Motor renewal", body, rd,
                ["uae", "motor", "sms_style", "ending_last4"],
                ins_expect("renewal_due", "Al Sagr National Insurance Company", ["al sagr", "alsagr"],
                           policy_kind="motor", renews_on=iso(exp), premium_minor=prem,
                           currency="AED", policy_last4=pol[-4:]))


def ren_zurich_usd():
    rd = recv_day()
    due = rd + timedelta(days=r.randint(10, 30))
    prem = amt(1200, 6000, paise=0.7)
    pol = f"8{nz_digits(7)}"
    body = f"""Dear {ae_name()},

Premium notice
Policy number: {pol}
Plan: Futura (whole of life protection)
Premium due date: {dfmt(due, 'd MM Y')}
Premium due: {usd(prem)}
Payment frequency: annual

Payment will be collected by credit card on the due date. If your card details have changed, please update them through your financial adviser.

Zurich International Life Limited
"""
    return case("AE", "Zurich International Life <policyservice@zurich-intl-mail.ae>",
                "Premium notice", body, rd, ["uae", "life", "usd"],
                ins_expect("renewal_due", "Zurich International Life Limited",
                           ["zurich international", "zurich international life"],
                           renews_on=iso(due), premium_minor=prem, currency="USD",
                           policy_last4=last4(pol)))


# ------------------------------------------------------------ policy issued
def iss_uae_motor(ins):
    insurer, aliases, mail, code = ins
    rd = recv_day()
    start = rd - timedelta(days=r.randint(0, 3))
    end = start + timedelta(days=364)
    base = amt(1000, 3900)
    vat = round(base * 0.05)
    total = base + vat
    pol = f"MOT-{code}-2026-{digits(6)}"
    mk, md = r.choice(CARS)
    name = ae_name()
    body = f"""Dear {name},

Thank you for choosing {insurer}. Your motor policy has been issued and the policy schedule and certificate of insurance are attached.

Policy No: {pol}
Vehicle: {mk} {md}, {plate()}
Cover: {r.choice(['Comprehensive', 'Comprehensive with agency repair', 'Comprehensive (non-agency)'])}
Period of insurance: {dfmt(start, 'd/m/Y')} to {dfmt(end, 'd/m/Y')}
Premium: {aed(base, 'AED ')}
VAT: {aed(vat, 'AED ')}
Total premium: {aed(total, 'AED ')}

Your policy is already linked with RTA, so you can go ahead with vehicle registration.

For roadside assistance call 800 4 RSA, available 24/7.
"""
    return case("AE", f"{insurer.split(' (')[0]} <{mail}>",
                f"Policy issued - {pol}", body, rd, ["uae", "motor", "vat_total", "period"],
                ins_expect("policy_issued", insurer, aliases, policy_kind="motor",
                           start_on=iso(start), premium_minor=total, currency="AED",
                           policy_last4=last4(pol)))


def iss_uae_motor_arabic():
    insurer, aliases = "Emirates Insurance Company PSC", ["emirates insurance"]
    rd = recv_day()
    start = rd
    prem = amt(1200, 3500)
    pol = f"{nz_digits(4)}/{digits(6)}/MC"
    body = f"""عميلنا العزيز،
تم إصدار وثيقة تأمين المركبة الخاصة بك بنجاح.
رقم الوثيقة: {pol}

Dear Customer,
Your motor insurance policy has been issued successfully.
Policy number: {pol}
Effective from: {dfmt(start, 'd-M-Y')}
Premium paid: {aed(prem, 'AED ')} (inclusive of VAT)

شكراً لاختياركم شركة الإمارات للتأمين
Thank you for choosing Emirates Insurance Company PSC.
"""
    return case("AE", "Emirates Insurance <motor@eminsco-mail.ae>",
                "تم إصدار الوثيقة | Policy issued", body, rd, ["uae", "motor", "bilingual_arabic"],
                ins_expect("policy_issued", insurer, aliases, policy_kind="motor",
                           start_on=iso(start), premium_minor=prem, currency="AED",
                           policy_last4=last4(pol), kind_alt="premium_paid"))


def iss_uae_group_health(which):
    insurer, aliases, tpa, company = which
    rd = recv_day()
    eff = date(2027, 1, 1)
    pol = f"{nz_digits(10)}"
    name = ae_name()
    body = f"""Dear {first(name)},

From {dfmt(eff, 'd MM Y')}, our group medical insurance moves to {insurer}, administered by {tpa}.

What this means for you:
- Your new policy number is {pol} and your member ID is on the new e-card attached to this mail.
- Your dependants registered with HR are covered from the same date.
- The network, co-pay and dental limits are in the benefits table attached.

Please stop using your old insurance card from {dfmt(eff, 'd MM Y')}. If anything on your e-card is wrong, reply to this mail before 10 January.

Best regards,
People Team
{company}
"""
    return case("AE", f"{company} HR <people@{company.split()[0].lower()}-group-mail.ae>",
                "New group medical insurance from 1 January", body, rd,
                ["uae", "health", "group_health", "employer"],
                ins_expect("policy_issued", insurer, aliases, policy_kind="health",
                           start_on=iso(eff), policy_last4=last4(pol)))


def iss_india_group_health():
    rd = recv_day()
    start = date(2027, 1, 1)
    end = date(2027, 12, 31)
    si = r.choice([300000, 500000]) * 100
    pol = f"4016/{nz_digits(8)}/00/000"
    body = f"""Hi all,

Our Group Health Insurance (GMC) for 2027 has been renewed with ICICI Lombard General Insurance Company Limited.

Policy No.: {pol}
Policy period: {dfmt(start, 'd-M-Y')} to {dfmt(end, 'd-M-Y')}
Sum Insured: {inr(si, '₹')} per family, floater
TPA: In-house claims team of the insurer

Your e-cards will be available on the IL TakeCare app from the first week of January. The premium is paid by the company; there is no deduction from your salary for self, spouse and children.

Regards,
HR Operations
Brightline Analytics Pvt. Ltd.
"""
    return case("IN", "HR Operations <hr-ops@brightline-analytics-mail.in>",
                "Group health insurance 2027 - policy details", body, rd,
                ["health", "group_health", "employer", "period"],
                ins_expect("policy_issued", "ICICI Lombard General Insurance Company Limited",
                           ["icici lombard"], policy_kind="health", start_on=iso(start),
                           sum_insured_minor=si, currency="INR", policy_last4=last4(pol)))


def iss_tata_aia_term():
    rd = recv_day()
    start = rd - timedelta(days=r.randint(2, 9))
    nxt = add_months(start, 12)
    prem = amt(9000, 36000, paise=0.5)
    sa = r.choice([5000000, 10000000, 15000000, 20000000]) * 100
    pol = f"U{nz_digits(9)}"
    body = f"""Dear {in_name()},

Welcome to Tata AIA. Your term insurance policy has been issued. Your e-policy pack is attached.

Plan name          : Tata AIA Sampoorna Raksha Promise
Policy number      : {pol}
Sum Assured        : {inr(sa, '₹ ')}
Annual premium     : {inr(prem, '₹ ')} (including GST)
Date of commencement : {dfmt(start, 'd/m/Y')}
Next premium due   : {dfmt(nxt, 'd/m/Y')}

You have a free look period of 30 days from the date you receive this policy.

Tata AIA Life Insurance Company Limited
"""
    return case("IN", "Tata AIA Life <welcome@tataaia-mail.in>",
                f"Welcome! Your policy {pol} is issued", body, rd, ["life", "term", "sum_assured", "next_due"],
                ins_expect("policy_issued", "Tata AIA Life Insurance Company Limited",
                           ["tata aia"], policy_kind="life_term", start_on=iso(start),
                           renews_on=iso(nxt), premium_minor=prem, currency="INR",
                           sum_insured_minor=sa, policy_last4=last4(pol)))


def iss_edelweiss_savings():
    rd = recv_day()
    start = rd - timedelta(days=r.randint(1, 6))
    nxt = add_months(start, 12)
    prem = r.choice([50000, 100000, 120000, 150000]) * 100
    sa = prem * 10 // 100 * 100
    pol = f"{nz_digits(9)}"
    body = f"""Dear {in_name()},

Congratulations! Your savings plan, Edelweiss Life Guaranteed Income STAR, is now in force.

Policy No: {pol}
Policy commencement date: {dfmt(start, 'd M Y')}
Annualised premium: {inr(prem, 'Rs. ')}
Sum Assured on death: {inr(sa, 'Rs. ')}
Premium payment term: 10 years
Next premium due on: {dfmt(nxt, 'd M Y')}

Your policy document is attached. Please read it and keep it safe.

Edelweiss Life Insurance Company Limited
"""
    return case("IN", "Edelweiss Life <care@edelweisslife-mail.in>",
                "Your policy is issued", body, rd, ["life", "savings_plan", "next_due"],
                ins_expect("policy_issued", "Edelweiss Life Insurance Company Limited",
                           ["edelweiss life", "edelweiss"], policy_kind="life_savings",
                           start_on=iso(start), renews_on=iso(nxt), premium_minor=prem,
                           currency="INR", sum_insured_minor=sa, policy_last4=last4(pol)))


def iss_digit_health():
    rd = recv_day()
    start = rd + timedelta(days=r.randint(0, 2))
    end = start + timedelta(days=364)
    prem = amt(8000, 26000)
    si = r.choice([500000, 1000000]) * 100
    pol = f"D{nz_digits(9)}"
    body = f"""Hey {first(in_name())}!

Your Digit Health Insurance policy is ready. We've attached the policy PDF.

Policy number: {pol}
Policy period: {dfmt(start, 'M d, Y')} - {dfmt(end, 'M d, Y')}
Sum Insured: {inr(si, '₹')}
Premium paid: {inr(prem, '₹')}

Claims? Just call 1800-258-4242 or use the app. Simple.

Go Digit General Insurance Ltd.
"""
    return case("IN", "Digit Insurance <hello@godigit-mail.in>", "Your health policy is here!", body, rd,
                ["health", "period", "casual"],
                ins_expect("policy_issued", "Go Digit General Insurance Ltd.", ["digit", "go digit"],
                           policy_kind="health", start_on=iso(start), premium_minor=prem,
                           currency="INR", sum_insured_minor=si, policy_last4=last4(pol),
                           kind_alt="premium_paid"))


def iss_acko_car():
    rd = recv_day()
    start = rd
    end = start + timedelta(days=364)
    prem = amt(5200, 19000)
    pol = f"BCPR{nz_digits(8)}/{digits(2)}"
    mk, md = r.choice(IN_CARS)
    body = f"""Your car insurance policy is ready!

Car: {mk} {md}
Policy no: {pol}
Valid from {dfmt(start, 'd M Y')} to {dfmt(end, 'd M Y')}
Amount paid: {inr(prem, '₹')}

Keep a copy of the policy in the car or on DigiLocker.

Acko General Insurance Limited
"""
    return case("IN", "ACKO <policy@acko-mail.in>", "Policy issued for your car", body, rd,
                ["motor", "short", "paid"],
                ins_expect("policy_issued", "Acko General Insurance Limited", ["acko"],
                           policy_kind="motor", start_on=iso(start), premium_minor=prem,
                           currency="INR", policy_last4=last4(pol), kind_alt="premium_paid"))


def iss_uae_travel(which):
    insurer, aliases, mail = which
    rd = recv_day(1, 18)
    start = rd + timedelta(days=r.randint(3, 12))
    end = start + timedelta(days=r.randint(6, 20))
    prem = amt(85, 420)
    pol = f"TRV{nz_digits(9)}"
    body = f"""Dear {ae_name()},

Your travel insurance is confirmed. Have a safe trip!

Policy number: {pol}
Destination: {r.choice(['Worldwide excluding USA and Canada', 'Schengen', 'GCC', 'Asia'])}
Travel dates: {dfmt(start, 'd M Y')} to {dfmt(end, 'd M Y')}
Premium: {aed(prem, 'AED ')}

Keep the attached certificate handy: embassies may ask for it.
Emergency assistance, 24/7: +971 4 000 0000

{insurer}
"""
    return case("AE", f"{insurer} <{mail}>", "Your travel insurance certificate", body, rd,
                ["uae", "travel", "period"],
                ins_expect("policy_issued", insurer, aliases, policy_kind="travel",
                           start_on=iso(start), premium_minor=prem, currency="AED",
                           policy_last4=last4(pol)))


def iss_india_home():
    rd = recv_day()
    start = rd
    prem = amt(1800, 7500)
    si = r.randrange(2500000, 9000000, 100000) * 100
    pol = f"{nz_digits(4)} {digits(4)} {digits(4)} {digits(4)} 000"
    body = f"""Dear {in_name()},

Thank you for buying Bharat Griha Raksha home insurance through HDFC Bank. Your policy has been issued.

Policy No.: {pol}
Risk start date: {dfmt(start, 'd/m/Y')}
Policy term: 1 year
Sum Insured (Building): {inr(si, 'Rs. ')}
Premium: {inr(prem, 'Rs. ')} (incl. GST)

HDFC ERGO General Insurance Company Limited
"""
    return case("IN", "HDFC ERGO <policyservice@hdfcergo-mail.in>",
                "Policy issued: Bharat Griha Raksha", body, rd, ["home", "bank_sold", "spaced_number"],
                ins_expect("policy_issued", "HDFC ERGO General Insurance Company Limited",
                           ["hdfc ergo"], policy_kind="home", start_on=iso(start),
                           premium_minor=prem, currency="INR", sum_insured_minor=si,
                           policy_last4=last4(pol)))


def iss_royal_sundaram_renewed():
    rd = recv_day()
    start = rd + timedelta(days=r.randint(0, 3))
    end = start + timedelta(days=364)
    prem = amt(6000, 21000, paise=0.5)
    old = f"VPC{nz_digits(7)}000"
    new = f"VPC{nz_digits(7)}000"
    mk, md = r.choice(IN_CARS)
    body = f"""Dear {in_name()},

Thank you for renewing your private car policy with us. Your renewed policy schedule is attached.

Previous policy no.: {old}
Renewed policy no.: {new}
Vehicle: {mk} {md}
Period of insurance: {dfmt(start, 'd-M-Y')} to {dfmt(end, 'd-M-Y')} (both days inclusive)
Total premium: {inr(prem, 'Rs.')}

Royal Sundaram General Insurance Co. Limited
"""
    return case("IN", "Royal Sundaram <renewals@royalsundaram-mail.in>",
                "Renewed policy schedule", body, rd, ["motor", "renewed_schedule", "two_numbers"],
                ins_expect("policy_issued", "Royal Sundaram General Insurance Co. Limited",
                           ["royal sundaram"], start_on=iso(start), premium_minor=prem,
                           currency="INR", policy_last4=last4(new), kind_alt="premium_paid"))


def iss_lic_bond():
    rd = recv_day()
    start = rd - timedelta(days=r.randint(5, 15))
    mode = r.choice([("Yearly", 12), ("Half-Yearly", 6), ("Quarterly", 3)])
    nxt = add_months(start, mode[1])
    prem = amt(3500, 40000, paise=0.6)
    sa = r.choice([200000, 500000, 1000000]) * 100
    pol = nz_digits(9)
    body = f"""Dear Policyholder,

Your policy under LIC's Jeevan Labh (Plan 936), a non-linked, with-profits endowment plan, has been completed. The e-policy bond is attached.

Policy No.        : {pol}
Date of Commencement : {dfmt(start, 'd/m/Y')}
Sum Assured       : {inr(sa, 'Rs. ')}
Mode              : {mode[0]}
Instalment Premium : {inr(prem, 'Rs. ')}
Next Due Date     : {dfmt(nxt, 'd/m/Y')}

Life Insurance Corporation of India
"""
    return case("IN", "LIC of India <ebond@licindia-mail.in>", f"e-Policy bond: {pol}", body, rd,
                ["lic", "life", "endowment", "next_due"],
                ins_expect("policy_issued", *LIC, policy_kind="life_savings", start_on=iso(start),
                           renews_on=iso(nxt), premium_minor=prem, currency="INR",
                           sum_insured_minor=sa, policy_last4=last4(pol)))


# ------------------------------------------------------------- premium paid
def paid_lic_receipt():
    rd = recv_day()
    paid = rd - timedelta(days=r.randint(0, 2))
    mode = r.choice([("Yly", 12), ("Hly", 6), ("Qly", 3)])
    nxt = add_months(paid, mode[1]) if r.random() < 0.5 else add_months(paid.replace(day=min(paid.day, 28)), mode[1])
    inst = amt(3000, 30000, paise=0.5)
    gst = round(inst * 0.045)
    total = inst + gst
    pol = nz_digits(9)
    rupee = lambda m: f"{ind_group(m // 100)}.{m % 100:02d}"
    body = f"""LIFE INSURANCE CORPORATION OF INDIA
PREMIUM RECEIPT (e-Receipt)

Receipt No: {ref('', 10)}          Date: {dfmt(paid, 'd/m/Y')}
Policy No: {pol}     Plan/Term: 914/21     Mode: {mode[0]}
Name: {in_name().upper()}

(Amounts in Rs.)
Instalment Premium      {rupee(inst)}
GST                     {rupee(gst)}
Late Fee                0.00
Total Amount            {rupee(total)}

Next Due: {dfmt(nxt, 'd/m/Y')}
Paid via: Online (UPI)

This is a computer generated receipt and does not require a signature.
"""
    return case("IN", "LIC of India <ereceipt@licindia-mail.in>",
                f"Premium receipt for policy {pol}", body, rd, ["lic", "gst_total", "next_due", "rs_header"],
                ins_expect("premium_paid", *LIC, paid_on=iso(paid), renews_on=iso(nxt),
                           premium_minor=total, currency="INR", policy_last4=last4(pol)))


def paid_sms(which):
    rd = recv_day()
    paid = rd - timedelta(days=r.randint(0, 1))
    insurer, aliases, sender, mail = which
    prem = amt(2500, 30000, paise=0.3)
    pol = nz_digits(r.choice([8, 10]))
    variants = [
        f"Thank you for your payment of {inr(prem, 'Rs.')} towards policy {pol} on {sms_date(paid)}. -{sender}",
        f"Premium of {inr(prem, 'INR ')} received for Policy {pol} on {sms_date(paid)}. Thank you. {sender}",
        f"Dear Customer, we have received {inr(prem, 'Rs ')} for policy no. {masked(pol, 4, 'x')} on {sms_date(paid)}. Receipt will be emailed. -{sender}",
    ]
    body = r.choice(variants)
    return case("IN", f"{sender} <{mail}>", "Payment received", body, rd, ["sms_style", "paid"],
                ins_expect("premium_paid", insurer, aliases, paid_on=iso(paid), premium_minor=prem,
                           currency="INR", policy_last4=pol[-4:]))


def paid_uae_motor():
    insurer, aliases = "Fidelity United Insurance Company PSC", ["fidelity united"]
    rd = recv_day()
    paid = rd
    prem = amt(900, 3600, paise=0.5)
    pol = f"FU/MOT/{nz_digits(7)}"
    body = f"""PAYMENT RECEIPT

Received with thanks from {ae_name()} the sum of {aed(prem, 'AED ')} towards Motor policy {pol}.
Payment date: {dfmt(paid, 'd-M-Y')}
Payment mode: Credit card ending {digits(4)}

Fidelity United Insurance Company PSC
"""
    return case("AE", "Fidelity United <payments@fidelityunited-mail.ae>", "Payment receipt", body, rd,
                ["uae", "motor", "receipt"],
                ins_expect("premium_paid", insurer, aliases, policy_kind="motor", paid_on=iso(paid),
                           premium_minor=prem, currency="AED", policy_last4=last4(pol)))


def paid_autodebit(which):
    insurer, aliases, mail = which
    rd = recv_day()
    paid = rd - timedelta(days=r.randint(0, 1))
    prem = amt(9000, 34000)
    pol = nz_digits(r.choice([8, 11]))
    body = f"""Dear {in_name()},

The auto-debit for your health insurance policy {pol} was successful.

Amount debited: {inr(prem, '₹')}
Date: {dfmt(paid, 'd M Y')}
Payment method: UPI AutoPay

Your policy stays active with no break in cover. The renewed policy document will reach you within 7 working days.

{insurer}
"""
    return case("IN", f"{insurer.split(' Limited')[0].split(' Company')[0]} <{mail}>",
                "Auto-debit successful", body, rd, ["health", "autodebit"],
                ins_expect("premium_paid", insurer, aliases, policy_kind="health", paid_on=iso(paid),
                           premium_minor=prem, currency="INR", policy_last4=last4(pol)))


def paid_gateway():
    rd = recv_day()
    paid = rd
    prem = amt(8000, 30000, paise=0.4)
    pol = nz_digits(8)
    body = f"""Payment Successful

Merchant: Care Health Insurance Limited
Amount: {inr(prem, '₹')}
Policy/Proposal No: {pol}
Transaction ID: BD{nz_digits(12)}
Date & Time: {dfmt(paid, 'd-M-Y')} {r.randint(10, 23)}:{r.randint(10, 59)}

This is an auto-generated mail from BillDesk on behalf of the merchant. For questions about your policy, contact the merchant.
"""
    return case("IN", "BillDesk <payments@billdesk-mail.in>", "Payment Successful - Care Health Insurance",
                body, rd, ["insurer_merchant", "gateway"],
                ins_expect("premium_paid", "Care Health Insurance Limited", ["care health"],
                           paid_on=iso(paid), premium_minor=prem, currency="INR",
                           policy_last4=last4(pol)))


def paid_bank_billpay():
    rd = recv_day()
    paid = rd
    prem = amt(6000, 60000, paise=0.3)
    pol = nz_digits(8)
    body = f"""Dear Customer,

Your BillPay transaction is successful.

Biller: ICICI Prudential Life Insurance
Consumer No. (Policy No.): {pol}
Amount: {inr(prem, 'INR ')}
Debited from A/c: XXXXXXXX{digits(4)}
Date: {dfmt(paid, 'd/m/Y')}
Reference No: {ref('HD', 10)}

Regards,
HDFC Bank
"""
    return case("IN", "HDFC Bank InstaAlerts <alerts@hdfcbank-mail.in>",
                "BillPay: payment to ICICI Prudential Life Insurance successful", body, rd,
                ["bank_billpay", "insurer_merchant"],
                ins_expect("premium_paid", "ICICI Prudential Life Insurance Company Limited",
                           ["icici prudential life", "icici prudential", "icici pru"],
                           paid_on=iso(paid), premium_minor=prem, currency="INR",
                           policy_last4=last4(pol)))


def paid_monthly_term():
    rd = recv_day()
    paid = rd - timedelta(days=r.randint(0, 2))
    nxt = add_months(paid, 1)
    prem = amt(700, 3200, paise=0.5)
    pol = nz_digits(8)
    body = f"""Dear {in_name()},

We have received your monthly premium of {inr(prem, '₹')} for your term plan, PNB MetLife Mera Term Plan Plus, policy {pol}, on {dfmt(paid, 'd MM Y')}.

Next premium due: {dfmt(nxt, 'd MM Y')}

Thank you for staying protected.
PNB MetLife India Insurance Company Limited
"""
    return case("IN", "PNB MetLife <service@pnbmetlife-mail.in>", "Premium received - thank you", body, rd,
                ["life", "term", "monthly", "next_due"],
                ins_expect("premium_paid", "PNB MetLife India Insurance Company Limited",
                           ["pnb metlife"], policy_kind="life_term", paid_on=iso(paid),
                           renews_on=iso(nxt), premium_minor=prem, currency="INR",
                           policy_last4=last4(pol)))


def paid_uae_health_instalment():
    rd = recv_day()
    paid = rd
    prem = amt(600, 2400, paise=0.5)
    pol = f"MED/{nz_digits(6)}/2026"
    body = f"""Dear {ae_name()},

We confirm receipt of your quarterly instalment of {aed(prem, 'AED ')} for your medical insurance policy {pol}, received on {dfmt(paid, 'd M Y')}.

Your next instalment will be collected automatically from the same card.

Watania Takaful General PJSC
"""
    return case("AE", "Watania Takaful <care@watania-mail.ae>", "Instalment received", body, rd,
                ["uae", "health", "instalment", "takaful"],
                ins_expect("premium_paid", "Watania Takaful General PJSC", ["watania"],
                           policy_kind="health", paid_on=iso(paid), premium_minor=prem,
                           currency="AED", policy_last4=last4(pol)))


def paid_hdfc_life_savings():
    rd = recv_day()
    paid = rd - timedelta(days=1)
    nxt = add_months(paid, 12)
    prem = r.choice([60000, 100000, 150000]) * 100
    pol = nz_digits(8)
    body = f"""Dear {in_name()},

Thank you for paying the premium for HDFC Life Sanchay Plus, your savings plan.

Policy number: {pol}
Premium received: {inr(prem, 'Rs. ')}
Received on: {dfmt(paid, 'd/m/Y')}
Next due date: {dfmt(nxt, 'd/m/Y')}

The premium receipt is attached and is also available on the HDFC Life app.

HDFC Life Insurance Company Limited
"""
    return case("IN", "HDFC Life <service@hdfclife-notify.in>", "Premium receipt", body, rd,
                ["life", "savings_plan", "next_due"],
                ins_expect("premium_paid", "HDFC Life Insurance Company Limited", ["hdfc life"],
                           policy_kind="life_savings", paid_on=iso(paid), renews_on=iso(nxt),
                           premium_minor=prem, currency="INR", policy_last4=last4(pol)))


def paid_star_will_send():
    rd = recv_day()
    paid = rd
    prem = amt(11000, 36000)
    pol = f"P/{nz_digits(6)}/01/2027/{digits(6)}"
    body = f"""Dear {in_name()},

Thank you for renewing with Star Health. We have received {inr(prem, 'Rs. ')} on {dfmt(paid, 'd-M-Y')} towards the renewal of your health insurance policy {pol}.

Your renewed policy will be sent to this email address within 3 working days.

Star Health and Allied Insurance Co. Ltd.
"""
    return case("IN", "Star Health <payments@starhealth-notify.in>", "Renewal payment received", body, rd,
                ["health", "will_be_sent"],
                ins_expect("premium_paid", "Star Health and Allied Insurance Co. Ltd.", ["star health"],
                           policy_kind="health", paid_on=iso(paid), premium_minor=prem,
                           currency="INR", policy_last4=last4(pol)))


def paid_takaful_contribution():
    rd = recv_day()
    paid = rd
    prem = amt(700, 2600, paise=0.4)
    pol = f"MTK-{nz_digits(8)}"
    body = f"""Assalamu alaikum {ae_name()},

Your contribution of {aed(prem, 'AED ')} for motor takaful certificate {pol} has been received on {dfmt(paid, 'd/m/Y')}.

Jazakum Allahu khairan for choosing Methaq Takaful Insurance Company PSC.
"""
    return case("AE", "Methaq Takaful <service@methaq-mail.ae>", "Contribution received", body, rd,
                ["uae", "motor", "takaful", "contribution"],
                ins_expect("premium_paid", "Methaq Takaful Insurance Company PSC", ["methaq"],
                           policy_kind="motor", paid_on=iso(paid), premium_minor=prem,
                           currency="AED", policy_last4=last4(pol)))


def paid_lic_sms_bilingual():
    rd = recv_day()
    paid = rd
    prem = amt(2500, 25000, paise=0.5)
    pol = nz_digits(9)
    a = inr(prem, "Rs.")
    body = (f"पॉलिसी सं. {pol} हेतु {a} प्रीमियम प्राप्त हुआ, धन्यवाद। "
            f"Received premium {a} for Pol {pol} on {sms_date(paid)}. Thank you. -LIC")
    return case("IN", "LIC of India <alerts@licindia-mail.in>", "Premium received", body, rd,
                ["lic", "sms_style", "bilingual_hindi"],
                ins_expect("premium_paid", *LIC, paid_on=iso(paid), premium_minor=prem,
                           currency="INR", policy_last4=last4(pol)))


# ------------------------------------------------------------- claim update
def clm_auto_ack(which):
    insurer, aliases, mail, country, kindword, pk = which
    rd = recv_day()
    cur = "INR" if country == "IN" else "AED"
    amount = amt(15000, 180000) if cur == "INR" else amt(900, 14000)
    show_amt = r.random() < 0.7
    pol = nz_digits(10) if country == "IN" else f"P{nz_digits(8)}"
    clm = f"CL{nz_digits(9)}"
    lines = [
        "*** This is an auto-generated mail. Please do not reply. ***",
        "",
        f"Dear Customer,",
        "",
        f"We have registered your {kindword} claim. Please quote the claim number in all future correspondence.",
        "",
        f"Claim No.  : {clm}",
        f"Policy No. : {pol}",
    ]
    if show_amt:
        lines.append(f"Amount claimed : {money(cur, amount)}")
    lines += ["", "Our claims team will review the documents and update you within 7 working days.", "", insurer]
    return case(country, f"Claims Desk <{mail}>", f"Claim registered: {clm}", "\n".join(lines), rd,
                ["auto_ack", "submitted"] + ([pk] if pk else []),
                ins_expect("claim_update", insurer, aliases, policy_kind=pk, claim_status="submitted",
                           claim_amount_minor=amount if show_amt else None, currency=cur,
                           policy_last4=last4(pol)))


def clm_tpa_query(which):
    insurer, aliases, tpa, mail = which
    rd = recv_day()
    claimed = amt(18000, 140000)
    pol = nz_digits(r.choice([10, 12]))
    cid = f"{nz_digits(8)}"
    body = f"""Dear {in_name()},

Claim ID: {cid}
Insurer: {insurer}
Policy No: {pol}
Claimed amount: {inr(claimed, 'Rs. ')}
Hospital: {r.choice(['Sunrise Multispeciality Hospital', 'Lakeview Medical Centre', 'Greenfield Hospital'])}

Your reimbursement claim is on hold as the following documents are pending:
1. Final hospital bill with break-up
2. Pharmacy bills with prescriptions
3. Cancelled cheque with your name printed

Please upload them within 15 days so that we can process your claim.

{tpa} (TPA)
"""
    return case("IN", f"{tpa} <claims@{tpa.split()[0].lower()}-tpa-mail.in>",
                f"Documents required for claim {cid}", body, rd, ["health", "tpa", "info_requested"],
                ins_expect("claim_update", insurer, aliases, claim_status="info_requested",
                           claim_amount_minor=claimed, currency="INR", policy_last4=last4(pol)))


def clm_cashless_approved(which):
    insurer, aliases, tpa = which
    rd = recv_day()
    approved = amt(40000, 250000, paise=0, step=500)
    pol = nz_digits(16)
    body = f"""CASHLESS AUTHORISATION LETTER

To: The Insurance Desk, {r.choice(['Apollo Spectra', 'Fortune Care Hospital', 'St. Marys Hospital'])}
Patient: {in_name()}
Policy No: {pol}
Insurer: {insurer}

We are pleased to inform you that cashless facility has been approved for an amount of {inr(approved, 'Rs. ')} towards the planned procedure.
Please note that non-payable items will be recovered from the patient at discharge.

For {tpa}
Authorised signatory
"""
    return case("IN", f"{tpa} <preauth@{tpa.split()[0].lower()}-tpa-mail.in>",
                "Cashless authorisation approved", body, rd, ["health", "tpa", "approved", "letter"],
                ins_expect("claim_update", insurer, aliases, claim_status="approved",
                           claim_amount_minor=approved, currency="INR", policy_last4=last4(pol)))


def clm_reimb_paid(which):
    insurer, aliases, mail = which
    rd = recv_day()
    claimed = amt(20000, 90000)
    ded = amt(500, 6000)
    paid = claimed - ded
    on = rd - timedelta(days=r.randint(0, 2))
    pol = nz_digits(10)
    body = f"""Dear {in_name()},

Your health insurance claim has been settled.

Policy number      : {pol}
Claim number       : {ref('RC', 9)}
Amount claimed     : {inr(claimed, '₹ ')}
Deductions         : {inr(ded, '₹ ')} (non-medical items)
Amount paid        : {inr(paid, '₹ ')}
Paid on            : {dfmt(on, 'd/m/Y')} by NEFT, UTR {ref('UTIBH', 10)}

The settlement letter with item-wise deductions is attached.

{insurer}
"""
    return case("IN", f"{insurer.split(' Co')[0].split(' Limited')[0]} <{mail}>",
                "Claim settled", body, rd, ["health", "paid", "deductions_table"],
                ins_expect("claim_update", insurer, aliases, policy_kind="health", claim_status="paid",
                           claim_amount_minor=paid, currency="INR", policy_last4=last4(pol)))


def clm_rejected(which):
    insurer, aliases, mail = which
    rd = recv_day()
    claimed = amt(12000, 80000)
    pol = nz_digits(9)
    body = f"""Dear {in_name()},

Sub: Repudiation of claim no. {ref('', 9)} under policy {pol}

We have carefully reviewed your claim for {inr(claimed, 'Rs. ')}. We regret that the claim cannot be admitted, as the treatment is for a condition that falls within the two-year waiting period under the policy terms.

If you disagree with this decision, you may write to our Grievance Cell or approach the Insurance Ombudsman.

Claims Department
{insurer}
"""
    return case("IN", f"Claims <{mail}>", "Claim decision", body, rd, ["health", "rejected", "repudiation"],
                ins_expect("claim_update", insurer, aliases, claim_status="rejected",
                           claim_amount_minor=claimed, currency="INR", policy_last4=last4(pol)))


def clm_uae_motor_approved(ins):
    insurer, aliases, mail, code = ins
    rd = recv_day()
    lpo = amt(1800, 16000, paise=0)
    pol = f"P/{r.randint(1, 9):02d}/{code}/2026/{digits(5)}"
    clm = f"MC-{nz_digits(7)}"
    body = f"""Dear {ae_name()},

Your motor claim {clm} under policy {pol} for vehicle {plate()} has been approved.

Repair: agency garage
LPO amount: {aed(lpo, 'AED ')}
Excess payable by you at the garage: AED 500.00

The garage will contact you once the parts arrive. Replacement car: not covered under your policy.

Motor Claims
{insurer}
"""
    return case("AE", f"Motor Claims <{mail}>", f"Claim approved - {clm}", body, rd,
                ["uae", "motor", "approved", "lpo", "excess_distractor"],
                ins_expect("claim_update", insurer, aliases, policy_kind="motor", claim_status="approved",
                           claim_amount_minor=lpo, currency="AED", policy_last4=last4(pol)))


def clm_uae_health_paid(which):
    insurer, aliases, tpa = which
    rd = recv_day()
    claimed = amt(300, 2400, paise=0.5)
    approved = claimed - amt(20, 200)
    card = f"{nz_digits(3)}-{digits(3)}-{digits(6)}-{digits(2)}"
    body = f"""Dear Member,

Your reimbursement claim has been processed.

Insurer: {insurer}
Member card no.: {card}
Claimed: {aed(claimed, 'AED ')}
Approved and paid: {aed(approved, 'AED ')}
Paid to IBAN ending {digits(4)}

Disallowed items are listed in the attached claim statement.

{tpa}
"""
    return case("AE", f"{tpa} <claims@{tpa.lower()}-tpa-mail.ae>", "Reimbursement claim settled", body, rd,
                ["uae", "health", "tpa", "paid", "member_card_only"],
                ins_expect("claim_update", insurer, aliases, claim_status="paid",
                           claim_amount_minor=approved, currency="AED"))


def clm_travel_info():
    rd = recv_day()
    claimed = amt(400, 3200)
    pol = nz_digits(10)
    body = f"""Dear {in_name()},

Thank you for submitting your travel insurance claim under policy {pol}.

Claimed amount: USD {west_group(claimed // 100)}.{claimed % 100:02d}

To proceed, we need:
- Copy of the passport pages with entry and exit stamps
- Original medical bills from the overseas clinic
- Boarding passes for the onward journey

Please reply with these within 30 days.

Travel Claims Team
Tata AIG General Insurance Company Limited
"""
    return case("IN", "Tata AIG Travel Claims <travelclaims@tataaig-mail.in>",
                "Additional documents needed for your claim", body, rd, ["travel", "usd", "info_requested"],
                ins_expect("claim_update", "Tata AIG General Insurance Company Limited", ["tata aig"],
                           policy_kind="travel", claim_status="info_requested", claim_amount_minor=claimed,
                           currency="USD", policy_last4=last4(pol)))


def clm_sms_approved(which):
    insurer, aliases, sender, mail = which
    rd = recv_day()
    a = amt(8000, 150000, paise=0, step=100)
    pol = nz_digits(10)
    clm = nz_digits(8)
    body = (f"Claim No. {clm} for {inr(a, 'Rs ')} under policy {masked(pol, 4, 'X')} has been approved. "
            f"Amount will be paid to the hospital directly. -{sender}")
    return case("IN", f"{sender} <{mail}>", "Claim approved", body, rd, ["sms_style", "approved"],
                ins_expect("claim_update", insurer, aliases, claim_status="approved", claim_amount_minor=a,
                           currency="INR", policy_last4=pol[-4:]))


def clm_uae_rejected():
    insurer, aliases = "Sukoon Insurance PJSC", ["sukoon"]
    rd = recv_day()
    claimed = amt(500, 6000, paise=0.5)
    pol = f"{nz_digits(8)}"
    body = f"""Dear {ae_name()},

We have reviewed your claim of {aed(claimed, 'AED ')} under policy {pol}.

Unfortunately, the claim has been declined because the condition was present before the policy start date and is excluded under your plan (pre-existing condition, no cover for the first 12 months).

You can ask for a review by replying with any medical records that show otherwise.

Sukoon Insurance PJSC
"""
    return case("AE", "Sukoon Claims <claims@sukoon-mail.ae>", "Update on your claim", body, rd,
                ["uae", "health_implied", "rejected"],
                ins_expect("claim_update", insurer, aliases, claim_status="rejected",
                           claim_amount_minor=claimed, currency="AED", policy_last4=last4(pol)))


def clm_partial():
    rd = recv_day()
    claimed = amt(60000, 200000)
    payable = claimed - amt(8000, 30000)
    pol = nz_digits(12)
    body = f"""Dear Sir/Madam,

Claim settlement intimation

Policy No.: {pol}
Claim amount: {inr(claimed, 'Rs.')}
Amount settled: {inr(payable, 'Rs.')}
Reason for difference: room rent above eligible limit (proportionate deduction), consumables not payable.

The amount settled has been transferred to your registered bank account.

The Oriental Insurance Company Limited
"""
    return case("IN", "Oriental Insurance <claims@orientalinsurance-mail.in>",
                "Claim settlement intimation", body, rd, ["psu", "paid", "partial"],
                ins_expect("claim_update", "The Oriental Insurance Company Limited",
                           ["oriental insurance"], claim_status="paid", claim_amount_minor=payable,
                           currency="INR", policy_last4=last4(pol)))


def clm_portal_submitted():
    rd = recv_day()
    claimed = amt(400, 3500)
    pol = f"GIG-{nz_digits(7)}"
    body = f"""Hi {first(ae_name())},

We've got your dental claim for {aed(claimed, 'AED ')} under policy {pol}. Our team will review it and we'll update you within 7 working days.

Track it anytime in the app under My claims.

GIG Gulf
"""
    return case("AE", "GIG Gulf <claims@giggulf-mail.ae>", "We've received your claim", body, rd,
                ["uae", "submitted", "casual"],
                ins_expect("claim_update", "GIG Gulf", ["gig gulf", "gig"], claim_status="submitted",
                           claim_amount_minor=claimed, currency="AED", policy_last4=last4(pol)))


# ------------------------------------------------------------- policy ended
def end_surrender(which):
    insurer, aliases, mail = which
    rd = recv_day()
    sv = amt(80000, 600000, paise=0.6)
    pol = nz_digits(8)
    on = rd - timedelta(days=r.randint(0, 3))
    body = f"""Dear {in_name()},

As requested, your policy {pol} has been surrendered. The surrender value of {inr(sv, '₹')} has been paid to your registered bank account on {dfmt(on, 'd/m/Y')}.

With this payment the policy stands terminated and no further benefits are payable under it.

{insurer}
"""
    return case("IN", f"Policy Servicing <{mail}>", "Surrender payout processed", body, rd,
                ["life", "surrendered", "payout"],
                ins_expect("policy_ended", insurer, aliases, end_reason="surrendered",
                           policy_last4=last4(pol)))


def end_surrender_usd():
    rd = recv_day()
    sv = amt(4000, 40000, paise=0.8)
    pol = f"8{nz_digits(7)}"
    body = f"""Dear {ae_name()},

We have processed your request to surrender policy {pol}. The surrender value of {usd(sv)} will be credited to your nominated account within 5 working days.

The policy has now ended and the life cover is no longer in force.

Zurich International Life Limited
"""
    return case("AE", "Zurich International Life <policyservice@zurich-intl-mail.ae>",
                "Surrender request processed", body, rd, ["uae", "life", "surrendered", "usd"],
                ins_expect("policy_ended", "Zurich International Life Limited",
                           ["zurich international", "zurich international life"],
                           end_reason="surrendered", policy_last4=last4(pol)))


def end_surrender_sms():
    rd = recv_day()
    sv = amt(50000, 400000, paise=0.5)
    pol = nz_digits(9)
    body = (f"Surrender value {inr(sv, 'Rs.')} for Pol {pol} credited to a/c XX{digits(4)} on "
            f"{sms_date(rd)}. The policy stands surrendered. -LIC")
    return case("IN", "LIC of India <alerts@licindia-mail.in>", "Surrender value paid", body, rd,
                ["lic", "sms_style", "surrendered", "account_last4_distractor"],
                ins_expect("policy_ended", *LIC, end_reason="surrendered", policy_last4=last4(pol)))


def end_lic_maturity():
    rd = recv_day()
    mv = amt(150000, 1200000, paise=0.3)
    pol = nz_digits(9)
    mat = rd - timedelta(days=r.randint(1, 20))
    body = f"""Dear Policyholder,

Maturity claim under Policy No. {pol}, which matured on {dfmt(mat, 'd/m/Y')}, has been settled.
Amount: {inr(mv, 'Rs.')}
Mode of payment: NEFT to your bank account ending {digits(4)}

We thank you for your patronage and look forward to serving you again.

Branch Manager
Life Insurance Corporation of India
"""
    return case("IN", "LIC of India <claims@licindia-mail.in>", "Maturity claim settled", body, rd,
                ["lic", "maturity", "payout"],
                ins_expect("policy_ended", *LIC, policy_last4=last4(pol), kind_alt="claim_update"))


def end_private_maturity():
    rd = recv_day()
    mv = amt(200000, 900000)
    pol = nz_digits(9)
    mat = rd - timedelta(days=r.randint(0, 10))
    body = f"""Dear {in_name()},

Congratulations! Your policy {pol} under Axis Max Life Smart Wealth Plan matured on {dfmt(mat, 'd M Y')}.

The maturity benefit of {inr(mv, '₹')} has been credited to your bank account. This completes your policy contract.

Axis Max Life Insurance Limited
"""
    return case("IN", "Axis Max Life <service@axismaxlife-mail.in>", "Your policy has matured", body, rd,
                ["life", "maturity", "payout", "renamed_insurer"],
                ins_expect("policy_ended", "Axis Max Life Insurance Limited",
                           ["axis max life", "max life"], policy_last4=last4(pol)))


def end_uae_motor_cancel(ins):
    insurer, aliases, mail, code = ins
    rd = recv_day()
    refund = amt(200, 1200, paise=0.6)
    pol = f"MOT-{code}-2026-{digits(6)}"
    body = f"""Dear {ae_name()},

Following the sale of your vehicle, your motor policy {pol} has been cancelled with effect from {dfmt(rd - timedelta(days=2), 'd/m/Y')}.

A pro-rata refund of {aed(refund, 'AED ')} will be credited to your card within 14 working days.

{insurer}
"""
    return case("AE", f"Policy Services <{mail}>", "Policy cancellation confirmation", body, rd,
                ["uae", "motor", "cancelled", "refund"],
                ins_expect("policy_ended", insurer, aliases, policy_kind="motor", end_reason="cancelled",
                           policy_last4=last4(pol)))


def end_freelook():
    rd = recv_day()
    refund = amt(20000, 90000)
    pol = nz_digits(8)
    body = f"""Dear {in_name()},

We have received your request to cancel policy {pol} within the free look period. The policy has been cancelled and a refund of {inr(refund, 'Rs. ')}, after deducting stamp duty and the cost of medical tests, will be credited within 7 working days.

Bajaj Life Insurance Limited
"""
    return case("IN", "Bajaj Life <service@bajajlife-mail.in>", "Free look cancellation processed", body, rd,
                ["life", "freelook", "cancelled"],
                ins_expect("policy_ended", "Bajaj Life Insurance Limited", ["bajaj life", "bajaj allianz life"],
                           end_reason="cancelled", policy_last4=last4(pol)))


def end_term_lapsed():
    rd = recv_day()
    pol = nz_digits(8)
    body = f"""Dear {in_name()},

Your term insurance policy {pol} has lapsed as the premium was not paid within the grace period, and the revival period has also ended. The life cover under this policy has ceased and no benefit is payable.

If you need protection again, our advisors can help you with a new plan.

Ageas Federal Life Insurance Company Limited
"""
    return case("IN", "Ageas Federal Life <care@ageasfederal-mail.in>", "Policy status: lapsed", body, rd,
                ["life", "term", "lapsed", "final"],
                ins_expect("policy_ended", "Ageas Federal Life Insurance Company Limited",
                           ["ageas federal"], policy_kind="life_term", end_reason="lapsed",
                           policy_last4=last4(pol)))


def end_health_lapsed():
    rd = recv_day()
    exp = rd - timedelta(days=r.randint(31, 50))
    pol = nz_digits(10)
    body = f"""Dear {in_name()},

Your health insurance policy {pol} expired on {dfmt(exp, 'd-M-Y')}. As the renewal premium was not received within the 30 day grace period, the policy has lapsed and continuity benefits are lost.

You can buy a new policy, but fresh waiting periods will apply.

Manipal Cigna Health Insurance Company Limited
"""
    return case("IN", "ManipalCigna <care@manipalcigna-mail.in>", "Your policy has lapsed", body, rd,
                ["health", "lapsed"],
                ins_expect("policy_ended", "Manipal Cigna Health Insurance Company Limited",
                           ["manipal cigna", "manipalcigna"], policy_kind="health", end_reason="lapsed",
                           policy_last4=last4(pol)))


def end_ported_cancel():
    rd = recv_day()
    pol = nz_digits(8)
    body = f"""Dear {in_name()},

As per your portability request, your policy {pol} has been cancelled from the date your new policy with another insurer starts. Your continuity benefits have been shared with the new insurer.

Universal Sompo General Insurance Co. Ltd.
"""
    return case("IN", "Universal Sompo <care@universalsompo-mail.in>", "Policy cancelled on portability", body, rd,
                ["cancelled", "ported"],
                ins_expect("policy_ended", "Universal Sompo General Insurance Co. Ltd.",
                           ["universal sompo"], end_reason="cancelled", policy_last4=last4(pol)))


# =================================================================
# Insurance hard negatives
# =================================================================
def neg(source, country, frm, subject, body, tags):
    c = case(country, frm, subject, body, recv_day(), tags, None, source)
    return c


def n_ooo_staff(v):
    name = in_name() if v != 1 else ae_name()
    if v == 0:
        body = f"""I am out of the office from 22 December until 2 January with limited access to email.

For policy renewals, please write to renewals@starhealth-notify.in. For claims, call the 24x7 helpline 1800 425 2255.

Regards,
{name}
Relationship Manager, Star Health and Allied Insurance Co. Ltd."""
        return neg("neg_out_of_office", "IN", f"{name} <{first(name).lower()}.rm@starhealth-notify.in>",
                   "Automatic reply: Renewal of my policy", body, ["out_of_office", "insurer_staff"])
    if v == 1:
        body = f"""Thank you for your email. I am currently on annual leave and will return on 5 January 2027.

If your query is about a motor claim, please contact claims@orient-ins-mail.ae. For new policies and renewals, my colleague Ms. Joyce Abraham will assist you.

Best regards,
{name}
Senior Underwriter, Motor
Orient Insurance PJSC"""
        return neg("neg_out_of_office", "AE", f"{name} <underwriting@orient-ins-mail.ae>",
                   "Out of Office Re: Quote for car insurance", body, ["out_of_office", "insurer_staff", "uae"])
    body = f"""I'm away until Monday. Your mail has not been forwarded.

On Fri, 18 Dec 2026, {in_name()} wrote:
> Hi, my policy 5123 4401 is due for renewal next month. Can you share the premium?

{name}
Branch Sales, Tata AIA Life Insurance"""
    return neg("neg_out_of_office", "IN", f"{name} <{first(name).lower()}@tataaia-mail.in>",
               "Auto reply: policy renewal", body, ["out_of_office", "quoted_question"])


def n_auto_reply_ticket(v):
    if v == 0:
        body = f"""Dear Customer,

Thank you for writing to Niva Bupa. Your request has been logged with ticket number {ref('NB', 9)}.

We will respond within 48 working hours. Please do not reply to this mail.

Niva Bupa Health Insurance Company Limited"""
        return neg("neg_auto_reply", "IN", "Niva Bupa Care <noreply@nivabupa-mail.in>",
                   "We have received your email", body, ["auto_reply", "ticket"])
    body = f"""This is an automated acknowledgement.

We have received your request to update the address on your policy. Reference: SR-{nz_digits(7)}.
Address changes take up to 3 working days.

Customer Service, GIG Gulf"""
    return neg("neg_auto_reply", "AE", "GIG Gulf <noreply@giggulf-mail.ae>",
               "Acknowledgement: service request", body, ["auto_reply", "service_request", "uae"])


def n_otp(v):
    code = nz_digits(6)
    opts = [
        ("IN", "ICICI Lombard <otp@icicilombard-mail.in>", "OTP for login",
         f"{code} is your OTP to log in to the IL TakeCare app. It is valid for 10 minutes. Do not share it with anyone. -ICICI Lombard"),
        ("IN", "HDFC Life <otp@hdfclife-notify.in>", "One Time Password",
         f"Dear Customer, use OTP {code} to verify your mobile number for policy servicing. HDFC Life never asks for your OTP over a call."),
        ("AE", "Sukoon <noreply@sukoon-mail.ae>", "Your verification code",
         f"Your Sukoon verification code is {code}. It expires in 5 minutes. If you did not request this, ignore this message."),
        ("IN", "PolicyBazaar <otp@policybazaar-mail.in>", "Verification code",
         f"{code} is your PolicyBazaar verification code to view your policies. Valid for 3 minutes."),
    ]
    c, f, s, b = opts[v]
    return neg("neg_otp", c, f, s, b, ["otp", "insurer"])


def n_bank_otp(v):
    code = nz_digits(6)
    if v == 0:
        return neg("neg_bank_otp", "IN", "SBI <otp@sbi-alerts.in>", "OTP",
                   f"OTP for online purchase of Rs. 18,240.00 at STAR HEALTH INSURANCE on card ending {digits(4)} is {code}. Valid for 3 mins. Do not share. -SBI Card",
                   ["otp", "bank", "insurer_merchant"])
    return neg("neg_bank_otp", "AE", "Emirates NBD <noreply@emiratesnbd-mail.ae>", "Your one-time password",
               f"Use {code} to approve AED 1,984.50 at RAK INSURANCE ONLINE with your card ending {digits(4)}. Never share this code.",
               ["otp", "bank", "uae", "insurer_merchant"])


def n_subscription_premium(v):
    if v == 0:
        body = f"""Your Spotify Premium receipt

Hi {first(in_name())},
Your payment for Premium Individual was successful.
Amount: ₹119.00
Date: {dfmt(recv_day(), 'd M Y')}
Next billing date: 15 January 2027

Spotify"""
        return neg("neg_subscription_premium", "IN", "Spotify <no-reply@spotify-mail.in>",
                   "Your Spotify Premium receipt", body, ["premium_word", "subscription"])
    if v == 1:
        body = f"""Hi {first(ae_name())},

Your LinkedIn Premium Career subscription renews on 02 Jan 2027. We will charge AED 139.99 to your card ending {digits(4)}.

Manage your subscription in Settings."""
        return neg("neg_subscription_premium", "AE", "LinkedIn <billing@linkedin-mail.ae>",
                   "Your Premium subscription renews soon", body, ["premium_word", "renewal_word", "subscription"])
    body = f"""YouTube Premium

Thank you. Your membership has been renewed.
Amount charged: ₹149.00
Policy: cancel anytime from Purchases and memberships."""
    return neg("neg_subscription_premium", "IN", "YouTube <noreply@youtube-mail.in>",
               "Your YouTube Premium membership renewed", body, ["premium_word", "policy_word", "subscription"])


def n_expense_claim(v):
    if v == 0:
        body = f"""Expense report EXP-{nz_digits(5)} has been approved.

Submitted by: {ae_name()}
Total claimed: AED 412.50
Approved by: Finance
Payment: will be added to your December salary.

SAP Concur"""
        return neg("neg_expense_claim", "AE", "SAP Concur <notification@concur-mail.ae>",
                   "Your expense claim has been approved", body, ["claim_word", "approved_word", "work"])
    body = f"""Hi {first(in_name())},

Your reimbursement claim of ₹3,860 for 'Client visit cab fare' has been rejected by your manager.
Reason: receipts missing.

Resubmit in Zoho Expense."""
    return neg("neg_expense_claim", "IN", "Zoho Expense <notifications@zohoexpense-mail.in>",
               "Expense claim rejected", body, ["claim_word", "rejected_word", "work"])


def n_privacy_policy(v):
    body = """We've updated our Privacy Policy

We have updated how we collect and use your personal data to comply with the Digital Personal Data Protection Act, 2023. The updated policy takes effect on 1 January 2027.

No action is needed from you. Your insurance policies and premiums are not affected.

Aditya Birla Health Insurance Co. Limited"""
    return neg("neg_privacy_policy", "IN", "Aditya Birla Health Insurance <care@adityabirlahealth-mail.in>",
               "Update to our Privacy Policy", body, ["policy_word", "insurer"])


def n_topup_ad(v):
    if v == 0:
        body = """Your hospital bills are rising. Is your cover?

Add a Super Top-up of Rs. 20 lakh for just Rs. 7 a day*. No medical tests up to age 45.

Buy in 3 minutes. *Premium for a 30 year old, single member, Rs. 5 lakh deductible.

Care Health Insurance Limited. Insurance is the subject matter of solicitation."""
        return neg("neg_topup_ad", "IN", "Care Health <offers@carehealth-mail.in>",
                   "Increase your health cover by Rs. 20 lakh", body, ["marketing", "sample_price"])
    body = """Upgrade to Platinum: worldwide cover including the USA, annual limit AED 5,000,000, dental and optical.

Existing members get 10% off the first year's premium when upgrading before 31 January 2027.

Dubai Insurance Company PSC"""
    return neg("neg_topup_ad", "AE", "Dubai Insurance <offers@dubins-mail.ae>", "Upgrade your medical plan",
               body, ["marketing", "uae", "upgrade_offer"])


def n_term_offer(v):
    if v == 0:
        body = """Secure Rs. 1 crore life cover for your family at Rs. 490/month*

Term insurance from top insurers, compared in one place. Tax benefit u/s 80C.
*Premium for a 25 year old non-smoking male, 30 year cover.

Policybazaar Insurance Brokers Pvt. Ltd."""
        return neg("neg_term_offer", "IN", "Policybazaar <offers@policybazaar-mail.in>",
                   "1 crore term plan for less than a coffee a day", body, ["marketing", "not_held", "term"])
    body = f"""Dear {ae_name()},

As a valued Mashreq customer, you are pre-approved for Mashreq Life Protect: life cover of up to USD 500,000 with a monthly premium starting at USD 18.

Reply YES to get a call back from our insurance specialist.

Mashreq. Insurance products are underwritten by a third party insurer."""
    return neg("neg_term_offer", "AE", "Mashreq <offers@mashreq-mail.ae>", "Protect your family's future",
               body, ["marketing", "not_held", "bank_crosssell", "uae"])


def n_travel_quote(v):
    if v == 0:
        body = f"""Your travel insurance quote

Trip: Dubai to London, 12 Jan 2027 to 26 Jan 2027
Travellers: 2 adults
Best price: AED 186.00 (Tokio Marine, Gold plan)
Also: AED 142.00 (Orient, Silver plan)

This quote is valid for 7 days. Buy now to get covered.

yallacompare"""
        return neg("neg_travel_quote", "AE", "yallacompare <quotes@yallacompare-mail.ae>",
                   "Your travel insurance quote is ready", body, ["quote", "uae", "travel"])
    body = """Quote reference QT-55820134
Schengen travel insurance for 1 traveller, 15 days
Premium: Rs. 1,450 incl. GST
Sum insured: EUR 30,000

Complete your purchase before the quote expires on 31 Dec 2026.

Reliance General Insurance Company Limited"""
    return neg("neg_travel_quote", "IN", "Reliance General <quotes@reliancegeneral-mail.in>",
               "Your quote is valid till 31 Dec", body, ["quote", "travel", "si_words"])


def n_motor_quote(v):
    if v == 0:
        body = f"""Hi {first(ae_name())},

Here are your car insurance quotes for a 2022 Nissan Patrol:

1. Al Wathba, Comprehensive (agency): AED 3,450
2. Union Insurance, Comprehensive (non-agency): AED 2,780
3. Third party only: AED 950

Prices include VAT. Quotes are valid until midnight.

Souqalmal.com"""
        return neg("neg_motor_quote", "AE", "Souqalmal <car@souqalmal-mail.ae>",
                   "Your car insurance quotes", body, ["quote", "uae", "motor", "insurer_names"])
    body = """Your quote for two wheeler insurance

Vehicle: Honda Activa 6G
Plan: Comprehensive, 1 year
Premium: ₹1,812 (incl. GST)

Valid for 24 hours. Complete the payment to get your policy.

Acko"""
    return neg("neg_motor_quote", "IN", "ACKO <quotes@acko-mail.in>", "Your bike insurance quote", body,
               ["quote", "motor", "not_held"])


def n_warranty(v):
    if v == 0:
        body = f"""Thank you for purchasing Sharaf DG Extended Warranty.

Product: Samsung 65" QLED TV
Warranty period: 2 years after manufacturer warranty
Amount paid: AED 349.00
Certificate No: EW{nz_digits(8)}

To raise a claim, call 800 DG CARE."""
        return neg("neg_warranty", "AE", "Sharaf DG <care@sharafdg-mail.ae>", "Your extended warranty certificate",
                   body, ["warranty", "uae", "claim_word"])
    body = f"""Your Croma Zip Care plan is active

Product: Apple iPhone 16
Plan: Damage protection, 1 year
Plan start: {dfmt(recv_day(), 'd M Y')}
Amount: ₹4,999

Raise a service request on the Croma app if your device is damaged."""
    return neg("neg_warranty", "IN", "Croma <care@croma-mail.in>", "Your protection plan is active", body,
               ["warranty", "device_protection"])


def n_newsletter(v):
    if v == 0:
        body = """Health Matters - December edition

- 5 winter habits for a stronger immune system
- How to read your policy's room rent limit
- Claim tip: keep your pharmacy bills

Renew early and get 5% off on your health insurance premium.

ManipalCigna Health Insurance"""
        return neg("neg_newsletter", "IN", "ManipalCigna <newsletter@manipalcigna-mail.in>",
                   "Health Matters: December edition", body, ["newsletter", "renewal_word", "claim_word"])
    body = """The Sukoon Journal

Driving in fog: stay safe this winter
What your motor policy covers when it rains
Win a staycation: share your safe driving story

Sukoon Insurance PJSC"""
    return neg("neg_newsletter", "AE", "Sukoon <journal@sukoon-mail.ae>", "The Sukoon Journal, December",
               body, ["newsletter", "uae"])


def n_loan_emi(v):
    if v == 0:
        body = f"""Dear {in_name()},

Your home loan EMI of Rs. 42,318 for loan account XXXXXX{digits(4)} will be debited on 05-01-2027.

Outstanding principal: Rs. 31,48,205
Note: the premium of your home loan protection plan was funded with the loan at disbursement.

Axis Bank"""
        return neg("neg_loan_emi", "IN", "Axis Bank <loans@axisbank-mail.in>", "EMI reminder", body,
                   ["loan", "premium_word"])
    body = f"""Dear {ae_name()},

Your car loan instalment of AED 2,145.00 is due on 01 Jan 2027. Please keep sufficient balance in your account.

Remember: your vehicle insurance must stay valid for the whole loan tenure. Send us the renewed policy copy when you renew.

ADCB"""
    return neg("neg_loan_emi", "AE", "ADCB <loans@adcb-mail.ae>", "Instalment due", body,
               ["loan", "uae", "mentions_insurance"])


def n_card_statement(v):
    if v == 0:
        body = f"""Your HDFC Bank Credit Card statement for December 2026

Total amount due: Rs. 64,215.40
Minimum amount due: Rs. 3,220.00
Payment due date: 02-Jan-2027

Recent transactions:
05/12 STAR HEALTH INSURANCE   23,412.00
08/12 SWIGGY                   612.00
11/12 IRCTC                  2,340.00"""
        return neg("neg_card_statement", "IN", "HDFC Bank Credit Cards <statements@hdfcbank-mail.in>",
                   "Credit card statement", body, ["statement", "insurer_merchant"])
    body = f"""Statement summary, card ending {digits(4)}
Statement date: 15/12/2026
Total due: AED 4,812.30   Minimum due: AED 240.62   Due date: 09/01/2027

Transactions
02/12  ORIENT INSURANCE PJSC DUBAI   2,425.50
04/12  CARREFOUR MCC                   318.20
12/12  DEWA                            612.75"""
    return neg("neg_card_statement", "AE", "FAB Cards <statements@bankfab-mail.ae>", "Your card statement",
               body, ["statement", "uae", "insurer_merchant"])


def n_card_benefit(v):
    body = """Travel with peace of mind

Your Emirates NBD Skywards Infinite card gives you complimentary travel insurance when you book your flights with the card. Download the certificate from the app before you travel.

Terms apply."""
    return neg("neg_card_benefit", "AE", "Emirates NBD <offers@emiratesnbd-mail.ae>",
               "Complimentary travel insurance with your card", body, ["card_benefit", "uae"])


def n_cashback_claim(v):
    body = """Claim your AED 50 cashback!

You paid your DEWA bill with your Wio card. Tap 'Claim' in the app before 31 December to get AED 50 back.

Wio Bank"""
    return neg("neg_cashback_claim", "AE", "Wio <hello@wio-mail.ae>", "Your cashback is waiting", body,
               ["claim_word", "uae", "marketing"])


def n_flight_refund(v):
    body = f"""Refund request {ref('RF', 8)}

We have received your refund claim for booking ABX12K. The refund of ₹7,420 will be processed to the original payment method within 7 working days.

Note: the optional travel protection you bought with this booking is non-refundable.

IndiGo"""
    return neg("neg_flight_refund", "IN", "IndiGo <refunds@goindigo-mail.in>", "Refund claim received", body,
               ["claim_word", "travel", "mentions_insurance"])


def n_hospital_appt(v):
    body = f"""Appointment confirmed

Dr. Neha Kulkarni, Orthopaedics
Date: 28 Dec 2026, 11:30 AM
Location: Mediclinic City Hospital, Dubai Healthcare City

Please bring your Emirates ID and insurance card. Pre-approval from your insurer may be needed for MRI and physiotherapy."""
    return neg("neg_hospital_appointment", "AE", "Mediclinic <appointments@mediclinic-mail.ae>",
               "Your appointment is confirmed", body, ["hospital", "uae", "mentions_insurance"])


def n_wellness(v):
    body = """You walked 2,48,000 steps in November!

You've earned 180 HealthReturns. Use them to pay part of your renewal premium next year.

Keep moving.
Aditya Birla Health Insurance"""
    return neg("neg_wellness", "IN", "Activ Health <activ@adityabirlahealth-mail.in>", "Your HealthReturns this month",
               body, ["wellness", "renewal_word", "premium_word"])


def n_regulator(v):
    body = """Beware of spurious calls

IRDAI does not sell insurance or announce bonuses. Do not respond to calls offering refunds of premium or bonus on lapsed policies.

Report such calls to your insurer.

Bima Bharosa | Insurance Regulatory and Development Authority of India"""
    return neg("neg_regulator", "IN", "IRDAI Awareness <awareness@irdai-mail.in>", "Consumer alert", body,
               ["regulator", "premium_word"])


def n_mf_statement(v):
    body = f"""Consolidated Account Statement, November 2026

Folio {nz_digits(8)} | Parag Parikh Flexi Cap Fund - Direct Growth | Units 412.553 | Value Rs. 38,915.20
Folio {nz_digits(8)} | HDFC Balanced Advantage Fund - Direct Growth | Units 102.004 | Value Rs. 61,440.10

CAMS"""
    return neg("neg_mf_statement", "IN", "CAMS <donotreply@camsonline-mail.in>", "Your CAS for November", body,
               ["statement", "mf"])


def n_ulip_statement(v):
    body = f"""Unit statement for policy {nz_digits(8)}

Fund: Equity Growth Fund II
Units: 1,284.3310   NAV: 54.2210   Fund value: Rs. 69,636.89
Premium allocation and mortality charges for the quarter are shown in the attached statement.

Bajaj Life Insurance Limited"""
    return neg("neg_ulip_statement", "IN", "Bajaj Life <statements@bajajlife-mail.in>", "Your quarterly unit statement",
               body, ["statement", "ulip", "insurer"])


def n_gym_renewal(v):
    body = f"""Hi {first(ae_name())},

Your Fitness First membership renews on 3 January 2027. Membership fee: AED 3,150.00 for 12 months.

To freeze or cancel, visit the front desk before the renewal date.

Fitness First UAE"""
    return neg("neg_membership_renewal", "AE", "Fitness First <membership@fitnessfirst-mail.ae>",
               "Your membership renewal", body, ["renewal_word", "uae", "subscription"])


def n_domain_renewal(v):
    body = """Your domain pulse-family.in expires on 10 January 2027.

Auto-renew is on. We will charge Rs. 799.00 to your saved card on 03 January 2027.

GoDaddy"""
    return neg("neg_domain_renewal", "IN", "GoDaddy <renewals@godaddy-mail.in>", "Domain renewal notice", body,
               ["renewal_word", "expiry"])


def n_rta_renewal(v):
    body = """Vehicle registration renewal reminder

Your vehicle registration for plate Dubai L 44821 expires on 14/01/2027.
To renew: pass the technical inspection and make sure your vehicle insurance is valid for at least 13 months.

Roads and Transport Authority"""
    return neg("neg_rta_renewal", "AE", "RTA <noreply@rta-mail.ae>", "Registration renewal reminder", body,
               ["renewal_word", "uae", "mentions_insurance", "government"])


def n_payslip_gmc(v):
    body = f"""Payslip for December 2026

Employee: {in_name()}
Basic: 85,000.00
HRA: 34,000.00
Deductions:
  Provident Fund: 10,200.00
  Professional Tax: 200.00
  GMC premium recovery (parents): 1,250.00
Net pay: 1,07,350.00"""
    return neg("neg_payslip", "IN", "Payroll <payroll@brightline-analytics-mail.in>", "Payslip for December 2026",
               body, ["payslip", "premium_word", "work"])


def n_tax_proof(v):
    body = """Reminder: submit your investment proofs by 15 January

Upload proofs for 80C (life insurance premium receipts, PPF, ELSS) and 80D (health insurance premium receipts for self and parents) on the payroll portal.

Without proofs, tax will be deducted at the full rate in January and February."""
    return neg("neg_tax_proof", "IN", "Finance Team <finance@brightline-analytics-mail.in>",
               "Investment proof submission", body, ["tax", "premium_word", "work"])


def n_agent_greeting(v):
    body = f"""Wishing you and your family a Merry Christmas and a Happy New Year 2027!

Thank you for trusting me with your family's insurance needs. Do call me for any help with your policies.

{in_name()}
LIC Agent, Branch 7xx"""
    return neg("neg_agent_greeting", "IN", "LIC Agent <agent.greetings@gmail-mail.in>", "Season's greetings",
               body, ["greeting", "lic"])


def n_webinar(v):
    body = """Webinar: Retire rich with guaranteed income plans

Date: 7 January 2027, 7 PM IST
Speaker: Head of Products, Axis Max Life

Register now. Seats are limited."""
    return neg("neg_webinar", "IN", "Axis Max Life <events@axismaxlife-mail.in>", "You're invited: live webinar",
               body, ["marketing", "event"])


def n_job_alert(v):
    body = """New jobs for you

Claims Executive - Health, ICICI Lombard, Mumbai
Underwriter - Motor, Orient Insurance, Dubai
Relationship Manager - Bancassurance, HDFC Life, Pune

Naukri"""
    return neg("neg_job_alert", "IN", "Naukri <jobs@naukri-mail.in>", "12 new jobs match your profile", body,
               ["jobs", "insurer_names"])


def n_claim_survey(v):
    body = """How was your claim experience?

Your recent claim has been closed. Tell us how we did in 2 minutes: your feedback helps us improve.

HDFC ERGO General Insurance"""
    return neg("neg_claim_survey", "IN", "HDFC ERGO <feedback@hdfcergo-mail.in>", "Rate your claim experience",
               body, ["survey", "claim_word"])


def n_quote_ready(v):
    body = f"""Hi {first(in_name())},

Your health insurance quote is ready.
Plan: Optima Secure, Sum insured Rs. 10 lakh, 2 adults
Premium: Rs. 21,844 per year

Complete your proposal form to buy.

HDFC ERGO"""
    return neg("neg_quote_ready", "IN", "HDFC ERGO <quotes@hdfcergo-mail.in>", "Your quote is ready", body,
               ["quote", "health", "si_words"])


def n_pet_offer(v):
    body = """Pets are family. Cover them too.

Pet insurance for dogs and cats from AED 45 a month: vet bills, surgery and third party liability.

Get a quote in 60 seconds.
Orient Insurance PJSC"""
    return neg("neg_pet_offer", "AE", "Orient Insurance <offers@orient-ins-mail.ae>", "Insurance for your pet",
               body, ["marketing", "uae", "not_held"])


def n_kyc_nominee(v):
    body = f"""Dear Policyholder,

As per regulatory guidelines, please update your KYC and nominee details for all your policies. Policies without updated KYC may face delays in claim settlement and maturity payout.

Update now on the customer portal.

SBI Life Insurance Co. Ltd."""
    return neg("neg_kyc_update", "IN", "SBI Life <info@sbilife-mail.in>", "Update your KYC", body,
               ["service_request", "claim_word", "maturity_word"])


def n_policy_loan(v):
    body = f"""Need funds? Get a loan against your policy.

You are eligible for a loan of up to Rs. 2,40,000 against your policy at 9% interest. No credit check, money in 48 hours.

Life Insurance Corporation of India"""
    return neg("neg_policy_loan_offer", "IN", "LIC of India <offers@licindia-mail.in>", "Loan against policy",
               body, ["loan", "lic", "marketing"])


def n_bonus_declaration(v):
    body = """Bonus declared for FY 2025-26

We are happy to announce a reversionary bonus of Rs. 48 per Rs. 1,000 sum assured for our participating savings plans. The bonus is added to eligible policies in force as on 31 March 2026.

Tata AIA Life Insurance Company Limited"""
    return neg("neg_bonus_declaration", "IN", "Tata AIA Life <info@tataaia-mail.in>", "Bonus declaration", body,
               ["bonus", "sum_assured_words", "savings_plan_words"])


def n_abandoned(v):
    body = """You're one step away

You left your car insurance purchase midway. Your price of Rs. 9,814 is saved for 24 hours.

Continue where you left off.
Go Digit General Insurance"""
    return neg("neg_abandoned_purchase", "IN", "Digit Insurance <hello@godigit-mail.in>", "Finish buying your policy",
               body, ["marketing", "abandoned", "motor"])


def n_open_enrolment(v):
    body = """Open enrolment for 2027 group medical insurance

The window to add or remove dependants is open from 20 to 31 December. After this, changes are only allowed for life events (marriage, birth).

Spouse and child cover is paid by the company; parents' cover is optional at your own cost (AED 4,800 per parent per year).

People Team"""
    return neg("neg_open_enrolment", "AE", "People Team <people@falcon-group-mail.ae>", "Open enrolment: group medical",
               body, ["group_health", "uae", "employer", "enrolment"])


def n_rental_cdw(v):
    body = """Your car rental booking

Pick-up: Dubai Airport T3, 27 Dec 2026, 10:00
Car: Toyota Yaris or similar
Rental: AED 420.00
Collision Damage Waiver: AED 90.00
Excess: AED 1,500

Booking ref: RX{0}""".format(nz_digits(7))
    return neg("neg_rental_cdw", "AE", "Rent-a-Car <bookings@rentacar-mail.ae>", "Booking confirmed", body,
               ["rental", "uae", "excess_word"])


def n_courier_insurance(v):
    body = """Shipment booked

AWB: 7842210554
From: Dubai, To: Kochi
Declared value: AED 1,200
Shipment insurance: AED 24.00
Total charged: AED 189.00

Aramex"""
    return neg("neg_courier_insurance", "AE", "Aramex <shipments@aramex-mail.ae>", "Your shipment is booked", body,
               ["courier", "uae", "mentions_insurance"])


def n_bank_crosssell(v):
    body = f"""Dear {in_name()},

Your savings account comes with a free personal accident cover of Rs. 2 lakh under PMSBY when you pay the yearly premium of Rs. 20. It will be auto-debited on 31 May unless you opt out.

Bank of Baroda"""
    return neg("neg_bank_crosssell", "IN", "Bank of Baroda <info@bankofbaroda-mail.in>", "Personal accident cover",
               body, ["bank", "scheme", "premium_word"])


def n_service_car(v):
    body = """Your car is due for its 40,000 km service

Book a slot at Al-Futtaim Toyota, Al Quoz. Service package from AED 690.

While you're here: renew your car insurance with our partner insurers at the service desk.

Al-Futtaim Toyota"""
    return neg("neg_car_service", "AE", "Al-Futtaim Toyota <service@alfuttaim-mail.ae>", "Service reminder", body,
               ["marketing", "uae", "renewal_word", "motor"])


def n_proposal_pending(v):
    body = f"""Dear {in_name()},

Thank you for your proposal {ref('PR', 8)} for a term plan. Before we can issue the policy, please complete your medical tests. Our partner lab will call you to book a home visit.

Premium paid will be refunded if the proposal is declined.

Axis Max Life Insurance"""
    return neg("neg_proposal_pending", "IN", "Axis Max Life <newbusiness@axismaxlife-mail.in>",
               "Next step: medical tests", body, ["proposal", "term", "premium_word"])


def n_dicgc_like(v):
    body = """Know your rights: Insurance Ombudsman

If your complaint with your insurer is not resolved in 30 days, you can approach the Insurance Ombudsman for free. Claims up to Rs. 50 lakh are covered.

Council for Insurance Ombudsmen"""
    return neg("neg_ombudsman_info", "IN", "CIO <info@cioins-mail.in>", "Insurance Ombudsman: know your rights", body,
               ["regulator", "claim_word"])


def n_switch_offer(v):
    if v == 0:
        body = """Is your car insurance expiring this month?

Switch to Tata AIG at renewal and keep your No Claim Bonus. Prices start at Rs. 2,094*.
*For a hatchback, third party only.

Tata AIG General Insurance Company Limited"""
        return neg("neg_switch_offer", "IN", "Tata AIG <offers@tataaig-mail.in>", "Renewing your car insurance? Read this",
                   body, ["marketing", "not_held", "motor", "renewal_word"])
    body = """Your car insurance renewal could cost less

Customers who switched to Insurance House at renewal saved up to 25% on comprehensive cover. Send us your current policy and we will beat the price.

Insurance House PSC"""
    return neg("neg_switch_offer", "AE", "Insurance House <offers@ih-notify.ae>", "Save at renewal", body,
               ["marketing", "not_held", "motor", "uae"])


def n_network_change(v):
    body = """Network update from 1 January 2027

The following providers leave the RN3 network: Al Noor Clinic Branch 2, Prime Medical Center Al Qusais.
Added: Aster Clinic JLT, Medcare Hospital Al Safa.

Your benefits are unchanged.
Neuron, on behalf of your insurer"""
    return neg("neg_network_change", "AE", "Neuron <network@neuron-tpa-mail.ae>", "Changes to your provider network",
               body, ["tpa", "uae", "network"])


def n_new_device(v):
    body = f"""New sign-in to your Care Health account

We noticed a sign-in from a new device (Chrome on Windows) on {dfmt(recv_day(), 'd M Y')} at 21:14 IST.
If this was you, no action is needed. If not, reset your password right away.

Care Health Insurance"""
    return neg("neg_security_alert", "IN", "Care Health <security@carehealth-mail.in>", "New sign-in to your account",
               body, ["security", "insurer"])


def n_bank_statement(v):
    body = f"""Account statement: 01-11-2026 to 30-11-2026
A/c No: XXXXXXXX{digits(4)}

Date        Narration                          Debit       Credit      Balance
03-11-2026  NACH-LIC OF INDIA PREMIUM          6,412.00                1,12,040.55
05-11-2026  SALARY NOV                                     1,42,500.00 2,54,540.55
19-11-2026  UPI-NIVA BUPA HEALTH              18,900.00                2,35,640.55

Kotak Mahindra Bank"""
    return neg("neg_bank_statement", "IN", "Kotak Mahindra Bank <statements@kotak-mail.in>",
               "Your account statement for November", body, ["statement", "insurer_lines"])


def n_insurer_dividend(v):
    body = """Dividend credited

ICICI Lombard General Insurance Co Ltd: interim dividend of Rs. 6.00 per share
Shares held: 40
Amount credited: Rs. 216.00 (after TDS)

KFin Technologies, Registrar"""
    return neg("neg_insurer_dividend", "IN", "KFintech <dividend@kfintech-mail.in>", "Dividend credit advice", body,
               ["shareholder", "insurer_name"])


def n_ooo_broker(v):
    body = """Thank you for your message. I am travelling and will reply after 3 January.

Urgent claims: please call our claims hotline on 800 BROKER.
Policy documents and renewals: service@gulfshield-brokers-mail.ae

Gulf Shield Insurance Brokers LLC"""
    return neg("neg_out_of_office", "AE", "Gulf Shield Brokers <advisor@gulfshield-brokers-mail.ae>",
               "Automatic reply: Motor claim update", body, ["out_of_office", "broker", "uae"])


# =================================================================
# Deposits
# =================================================================
B = {
    "sbi": ("State Bank of India", ["sbi", "state bank of india", "state bank"], "IN"),
    "pnb": ("Punjab National Bank", ["pnb", "punjab national"], "IN"),
    "bob": ("Bank of Baroda", ["bank of baroda", "bob", "baroda"], "IN"),
    "canara": ("Canara Bank", ["canara"], "IN"),
    "union": ("Union Bank of India", ["union bank"], "IN"),
    "indian": ("Indian Bank", ["indian bank"], "IN"),
    "boi": ("Bank of India", ["bank of india", "boi"], "IN"),
    "central": ("Central Bank of India", ["central bank of india", "central bank"], "IN"),
    "iob": ("Indian Overseas Bank", ["indian overseas", "iob"], "IN"),
    "uco": ("UCO Bank", ["uco"], "IN"),
    "mahabank": ("Bank of Maharashtra", ["bank of maharashtra", "mahabank"], "IN"),
    "hdfc": ("HDFC Bank Limited", ["hdfc bank", "hdfc"], "IN"),
    "icici": ("ICICI Bank Limited", ["icici bank", "icici"], "IN"),
    "axis": ("Axis Bank Limited", ["axis bank", "axis"], "IN"),
    "kotak": ("Kotak Mahindra Bank", ["kotak mahindra", "kotak"], "IN"),
    "idfc": ("IDFC FIRST Bank", ["idfc first", "idfc"], "IN"),
    "federal": ("The Federal Bank Ltd.", ["federal bank", "federal"], "IN"),
    "sib": ("The South Indian Bank Ltd.", ["south indian bank"], "IN"),
    "kvb": ("Karur Vysya Bank", ["karur vysya", "kvb"], "IN"),
    "dcb": ("DCB Bank", ["dcb"], "IN"),
    "rbl": ("RBL Bank", ["rbl"], "IN"),
    "au": ("AU Small Finance Bank", ["au small finance", "au bank", "au sfb"], "IN"),
    "ujjivan": ("Ujjivan Small Finance Bank", ["ujjivan"], "IN"),
    "suryoday": ("Suryoday Small Finance Bank", ["suryoday"], "IN"),
    "equitas": ("Equitas Small Finance Bank", ["equitas"], "IN"),
    "bajaj": ("Bajaj Finance Limited", ["bajaj finance", "bajaj"], "IN"),
    "shriram": ("Shriram Finance Limited", ["shriram finance", "shriram"], "IN"),
    "pnbhfl": ("PNB Housing Finance Limited", ["pnb housing"], "IN"),
    "mmfsl": ("Mahindra & Mahindra Financial Services Limited", ["mahindra finance", "mahindra & mahindra financial", "mahindra"], "IN"),
    "saraswat": ("Saraswat Co-operative Bank Ltd.", ["saraswat"], "IN"),
    "cosmos": ("The Cosmos Co-operative Bank Ltd.", ["cosmos"], "IN"),
    "enbd": ("Emirates NBD Bank PJSC", ["emirates nbd", "enbd"], "AE"),
    "adcb": ("Abu Dhabi Commercial Bank PJSC", ["adcb", "abu dhabi commercial"], "AE"),
    "fab": ("First Abu Dhabi Bank PJSC", ["fab", "first abu dhabi"], "AE"),
    "mashreq": ("Mashreqbank PSC", ["mashreq"], "AE"),
    "adib": ("Abu Dhabi Islamic Bank PJSC", ["adib", "abu dhabi islamic"], "AE"),
    "ei": ("Emirates Islamic Bank PJSC", ["emirates islamic"], "AE"),
    "dib": ("Dubai Islamic Bank PJSC", ["dubai islamic", "dib"], "AE"),
    "sib_ae": ("Sharjah Islamic Bank PJSC", ["sharjah islamic"], "AE"),
    "cbd": ("Commercial Bank of Dubai PSC", ["commercial bank of dubai", "cbd"], "AE"),
    "rak": ("The National Bank of Ras Al Khaimah (P.S.C.) - RAKBANK", ["rakbank", "rak bank", "national bank of ras al khaimah"], "AE"),
    "nbf": ("National Bank of Fujairah PJSC", ["national bank of fujairah", "nbf"], "AE"),
    "cbi": ("Commercial Bank International PSC", ["commercial bank international", "cbi"], "AE"),
    "hsbc": ("HSBC Bank Middle East Limited", ["hsbc"], None),
}


def bank(key):
    return B[key]


def dep_case(country, frm, subject, body, rd, tags, kind, key, cur, country_label="auto", **kw):
    name, aliases, home = bank(key)
    cl = home if country_label == "auto" else country_label
    return case(country, frm, subject, body, rd, tags,
                dep_expect(kind, name, aliases, currency=cur, country=cl, **kw))


def pct(bps, style=None):
    style = style or r.choice(["%", " %", "% p.a.", " % p.a.", "%p.a."])
    return f"{bps // 100}.{bps % 100:02d}{style}"


def rate_in():
    return r.choice([600, 625, 650, 670, 675, 680, 700, 705, 710, 715, 725, 730, 740, 750, 760, 775, 785])


def rate_ae():
    return r.choice([300, 325, 350, 360, 375, 385, 400, 410, 425, 440, 450, 475, 500])


def dep_no(n=12):
    return nz_digits(n)


def princ_in(lo=25000, hi=1500000, step=1000):
    return r.randrange(lo, hi, step) * 100


def princ_ae(lo=10000, hi=600000, step=1000):
    return r.randrange(lo, hi, step) * 100


def simple_maturity(p, bps, days):
    return p + round(p * bps * days / 3650000)


def quarterly_maturity(p, bps, days):
    q = days / 91.25
    return round(p * (1 + bps / 40000) ** q)


# ------------------------------------------------------------------ opened
PSU_SMS_OPEN = ["sbi", "canara", "indian", "boi", "central", "iob"]


def op_psu_sms(key):
    rd = recv_day()
    start = rd - timedelta(days=r.randint(0, 1))
    days = r.choice([365, 400, 444, 555, 730, 1095, 1111])
    mat = start + timedelta(days=days)
    p = princ_in(10000, 800000, 5000)
    bps = rate_in()
    num = dep_no(r.choice([11, 12, 15]))
    m = masked(num, 4, "X", r.choice([8, 11]))
    a = inr(p, r.choice(["Rs.", "Rs ", "INR "]))
    name = bank(key)[0]
    show_start = True
    if key == "sbi":
        body = (f"Dear Customer, your STDR A/c No {m} opened on {sms_date(start)} for {a} @ {pct(bps, '% p.a.')} "
                f"Maturity date {sms_date(mat)}. -SBI")
    elif key == "canara":
        body = (f"Your Term Deposit A/c {m} is opened for {a} on {sms_date(start)}. ROI {pct(bps, '%')}. "
                f"Due date {sms_date(mat)}. -Canara Bank")
    elif key == "indian":
        show_start = False
        body = (f"Dear customer, Deposit A/c ..{num[-4:]} opened with {a} for {days} days @ {pct(bps, '%')}. "
                f"Maturity {sms_date(mat)} -Indian Bank")
    elif key == "boi":
        body = (f"BOI: TDR A/c {m} credited with {a} on {sms_date(start)}, rate {pct(bps, '%')}, "
                f"maturity on {sms_date(mat)}. -Bank of India")
    elif key == "central":
        body = (f"FD of {a} booked in A/c No. {m} on {sms_date(start)}, ROI {pct(bps, '%')}, MD {sms_date(mat)} "
                f"- Central Bank of India")
    else:
        body = (f"IOB: Your Deposit a/c {m} opened on {sms_date(start)} for {a}. Int rate {pct(bps, '%')} p.a. "
                f"Matures on {sms_date(mat)}. Call 1800 425 4445 for help.")
    sender = {"sbi": "SBI", "canara": "Canara Bank", "indian": "Indian Bank", "boi": "Bank of India",
              "central": "Central Bank of India", "iob": "Indian Overseas Bank"}[key]
    return dep_case("IN", f"{sender} Alerts <alerts@{key}-bank-alerts.in>",
                    r.choice(["Transaction Alert", "Deposit Alert", "Alert"]), body, rd,
                    ["psu", "sms_style"] + ([] if show_start else ["days_tenure"]),
                    "opened", key, "INR", principal_minor=p, rate_bps=bps,
                    start_on=iso(start) if show_start else None, matures_on=iso(mat), last4=num[-4:])


def op_psu_bilingual(key):
    rd = recv_day()
    start = rd
    mat = add_months(start, r.choice([12, 24, 36]))
    p = princ_in(20000, 1000000, 5000)
    bps = rate_in()
    num = dep_no(14)
    m = masked(num, 4, "X", 10)
    a_hi = f"रु {ind_group(p // 100)}.00"
    a = inr(p, "Rs ")
    if key == "pnb":
        body = (f"प्रिय ग्राहक, आपका सावधि जमा खाता {m} दिनांक {dfmt(start, 'd/m/Y')} को {a_hi} से खोला गया। "
                f"Dear Customer, TD A/c {m} opened with {a} on {dfmt(start, 'd/m/Y')}, ROI {pct(bps, '%')}, "
                f"maturity date {dfmt(mat, 'd/m/Y')}. -PNB")
        sender = "PNB"
    elif key == "bob":
        body = (f"बैंक ऑफ़ बड़ौदा: आपकी सावधि जमा {m} में {a_hi} जमा। "
                f"Bank of Baroda: Your FD a/c {m} opened for {a} on {dfmt(start, 'd-m-Y')} @ {pct(bps, '%')}, "
                f"maturing {dfmt(mat, 'd-m-Y')}.")
        sender = "Bank of Baroda"
    else:
        body = (f"यूनियन बैंक: सावधि जमा खाता {m} खोला गया, राशि {a_hi}। "
                f"Union Bank: Fixed Deposit A/c {m} opened on {dfmt(start, 'd.m.Y')} for {a}. "
                f"Rate {pct(bps, '%')}. Maturity {dfmt(mat, 'd.m.Y')}.")
        sender = "Union Bank of India"
    return dep_case("IN", f"{sender} <alerts@{key}-bank-alerts.in>", "जमा सूचना / Deposit alert", body, rd,
                    ["psu", "sms_style", "bilingual_hindi"], "opened", key, "INR", principal_minor=p,
                    rate_bps=bps, start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


def op_private_email(key):
    rd = recv_day()
    start = rd - timedelta(days=r.randint(0, 2))
    months = r.choice([12, 15, 18, 24, 36])
    mat = add_months(start, months)
    days = (mat - start).days
    p = princ_in(50000, 2500000, 5000)
    bps = rate_in()
    show_ma = r.random() < 0.6
    ma = quarterly_maturity(p, bps, days)
    num = dep_no(r.choice([12, 14, 16]))
    name = bank(key)[0]
    short = {"hdfc": "HDFC Bank", "icici": "ICICI Bank", "axis": "Axis Bank", "kotak": "Kotak Mahindra Bank",
             "idfc": "IDFC FIRST Bank", "federal": "Federal Bank", "kvb": "Karur Vysya Bank", "rbl": "RBL Bank"}[key]
    lines = [
        f"Dear {in_name()},",
        "",
        f"Thank you for opening a Fixed Deposit with {short}. Here are the details:",
        "",
        f"Fixed Deposit No.: {num if r.random() < 0.5 else masked(num, 4, 'X')}",
        f"Deposit amount: {inr(p, r.choice(['INR ', '₹ ', 'Rs. ']))}",
        f"Rate of interest: {pct(bps, '% p.a.')}",
        f"Tenure: {months} months",
        f"Value date: {dfmt(start, r.choice(['d-M-Y', 'd/m/Y', 'd M Y']))}",
        f"Maturity date: {dfmt(mat, r.choice(['d-M-Y', 'd/m/Y', 'd M Y']))}",
    ]
    if show_ma:
        lines.append(f"Maturity amount: {inr(ma, r.choice(['INR ', '₹ ', 'Rs. ']))}")
    lines += [
        f"Interest payout: On maturity (quarterly compounding)",
        f"Maturity instruction: {r.choice(['Auto renew principal and interest', 'Credit to savings account', 'Auto renew principal, credit interest'])}",
        "",
        "Your deposit advice is attached. You can also see it in net banking under Deposits.",
        "",
        "Warm regards,",
        short,
    ]
    return dep_case("IN", f"{short} <deposits@{key}-bank-mail.in>",
                    r.choice(["Your Fixed Deposit has been booked", "Fixed Deposit opened successfully",
                              f"FD confirmation - {short}"]),
                    "\n".join(lines), rd, ["private", "table"] + (["maturity_amount"] if show_ma else []),
                    "opened", key, "INR", principal_minor=p, rate_bps=bps, start_on=iso(start),
                    matures_on=iso(mat), maturity_amount_minor=ma if show_ma else None, last4=num[-4:])


def op_sfb_app(key):
    rd = recv_day()
    start = rd
    days = r.choice([366, 500, 777, 1000])
    mat = start + timedelta(days=days)
    p = princ_in(10000, 500000, 1000)
    bps = r.choice([800, 825, 850, 860, 875, 900, 910])
    num = dep_no(14)
    short = bank(key)[0]
    body = f"""Hi {first(in_name())},

Your FD is live!

Amount: {inr(p, '₹')}
Interest rate: {pct(bps, '% p.a.')}
Tenure: {days} days
Booked on: {dfmt(start, 'M d, Y')}
Matures on: {dfmt(mat, 'M d, Y')}
FD account: ****{num[-4:]}

Deposits are insured by DICGC up to ₹5 lakh per depositor.

{short}
"""
    return dep_case("IN", f"{short} <care@{key}-sfb-mail.in>", "Your FD is live", body, rd,
                    ["sfb", "app", "dicgc_line"], "opened", key, "INR", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


def op_nbfc(key):
    rd = recv_day()
    start = rd - timedelta(days=r.randint(1, 4))
    months = r.choice([12, 24, 36, 44, 60])
    mat = add_months(start, months)
    p = princ_in(15000, 1000000, 5000)
    bps = r.choice([725, 740, 760, 785, 800, 815, 830, 845, 860, 880, 910])
    ma = quarterly_maturity(p, bps, (mat - start).days)
    num = f"{r.choice(['FD', 'D', 'TD'])}{nz_digits(9)}"
    short = bank(key)[0]
    body = f"""Dear {in_name()},

Thank you for investing in {short} Fixed Deposit. Your FD receipt is attached.

FD Number          : {num}
Deposit Amount     : {inr(p, 'Rs. ')}
Date of Deposit    : {dfmt(start, 'd/m/Y')}
Tenure             : {months} months
Rate of Interest   : {pct(bps, '% p.a.')}
Interest Payout    : Cumulative
Maturity Date      : {dfmt(mat, 'd/m/Y')}
Maturity Amount    : {inr(ma, 'Rs. ')}

Rated AAA/Stable by CRISIL. Deposits with NBFCs are not insured by DICGC.

{short}
"""
    return dep_case("IN", f"{short} <fd@{key}-mail.in>", "Your FD receipt", body, rd,
                    ["nbfc", "corporate_fd", "maturity_amount"], "opened", key, "INR", principal_minor=p,
                    rate_bps=bps, start_on=iso(start), matures_on=iso(mat), maturity_amount_minor=ma,
                    last4=last4(num))


def op_uae_conv(key):
    rd = recv_day()
    start = rd - timedelta(days=r.randint(0, 2))
    months = r.choice([1, 3, 6, 12])
    mat = add_months(start, months)
    p = princ_ae(10000, 800000, 5000)
    bps = rate_ae()
    num = dep_no(r.choice([10, 13]))
    short = {"enbd": "Emirates NBD", "adcb": "ADCB", "mashreq": "Mashreq", "cbd": "CBD", "rak": "RAKBANK",
             "nbf": "NBF", "cbi": "CBI"}[key]
    ma = simple_maturity(p, bps, (mat - start).days)
    show_ma = r.random() < 0.5
    body = f"""Dear {ae_name()},

Your Fixed Deposit has been successfully placed.

Deposit number: {masked(num, 4, '*')}
Amount: {aed(p, 'AED ')}
Interest rate: {pct(bps, '% p.a.')}
Start date: {dfmt(start, 'd M Y')}
Maturity date: {dfmt(mat, 'd M Y')}
{'Maturity amount: ' + aed(ma, 'AED ') if show_ma else 'Interest will be credited at maturity.'}
At maturity: {r.choice(['renew principal and interest', 'credit to your current account ending ' + digits(4)])}

Thank you for banking with {short}.
"""
    return dep_case("AE", f"{short} <deposits@{key}-bank-mail.ae>",
                    r.choice(["Fixed Deposit confirmation", "Your deposit is booked", "Deposit placement advice"]),
                    body, rd, ["uae", "conventional"] + (["maturity_amount"] if show_ma else []), "opened", key,
                    "AED", principal_minor=p, rate_bps=bps, start_on=iso(start), matures_on=iso(mat),
                    maturity_amount_minor=ma if show_ma else None, last4=num[-4:])


def op_uae_islamic(key):
    rd = recv_day()
    start = rd
    months = r.choice([3, 6, 12])
    mat = add_months(start, months)
    p = princ_ae(10000, 500000, 5000)
    bps = rate_ae()
    num = dep_no(12)
    if key == "adib":
        word, rate_word = "Mudaraba Term Investment", "Expected profit rate"
    elif key == "ei":
        word, rate_word = "Wakala Deposit", "Anticipated profit rate"
    else:
        word, rate_word = "Term Investment Deposit (Wakala)", "Expected profit rate"
    short = {"adib": "ADIB", "ei": "Emirates Islamic", "sib_ae": "Sharjah Islamic Bank"}[key]
    body = f"""Dear {ae_name()},

Your {word} has been booked.

Account: {num}
Investment amount: {aed(p, 'AED ')}
{rate_word}: {pct(bps, '% p.a.')}
Investment date: {dfmt(start, 'd/m/Y')}
Maturity date: {dfmt(mat, 'd/m/Y')}

The actual profit is paid at maturity and may differ from the expected rate. Profit is calculated as per Sharia principles.

{short}
"""
    return dep_case("AE", f"{short} <investments@{key}-mail.ae>", f"{word} confirmation", body, rd,
                    ["uae", "islamic", "expected_profit"], "opened", key, "AED", principal_minor=p,
                    rate_bps=bps, start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


def op_nre():
    rd = recv_day()
    start = rd - timedelta(days=1)
    mat = add_months(start, 24)
    p = princ_in(200000, 3000000, 10000)
    bps = rate_in()
    num = dep_no(16)
    body = f"""Dear {in_name()},

Your NRE Term Deposit has been opened from your NRE savings account.

Deposit A/c No : {masked(num, 4, 'X')}
Amount        : {inr(p, 'INR ')}
Period        : 2 years
Interest      : {pct(bps, '% p.a.')} (tax free in India for NRE deposits)
Opened on     : {dfmt(start, 'd-M-Y')}
Due date      : {dfmt(mat, 'd-M-Y')}

The South Indian Bank Ltd.
"""
    return dep_case("IN", "South Indian Bank <nri@sib-bank-mail.in>", "NRE deposit opened", body, rd,
                    ["private", "nre"], "opened", "sib", "INR", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


def op_fcnr():
    rd = recv_day()
    start = rd
    mat = add_months(start, 12)
    p = r.randrange(5000, 80000, 500) * 100
    bps = r.choice([450, 475, 500, 525])
    num = dep_no(14)
    body = f"""Dear {in_name()},

Your FCNR (B) deposit is booked.

Deposit number: {num}
Currency: USD
Amount: USD {west_group(p // 100)}.00
Rate: {pct(bps, '% p.a.')}
Start date: {dfmt(start, 'd/m/Y')}
Maturity date: {dfmt(mat, 'd/m/Y')}

The Federal Bank Ltd.
"""
    return dep_case("IN", "Federal Bank NRI <nri@federal-bank-mail.in>", "FCNR deposit confirmation", body, rd,
                    ["private", "fcnr", "usd"], "opened", "federal", "USD", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


def op_uae_usd():
    rd = recv_day()
    start = rd
    mat = add_months(start, 6)
    p = r.randrange(10000, 150000, 1000) * 100
    bps = r.choice([380, 400, 420, 435])
    num = dep_no(13)
    body = f"""Dear {ae_name()},

Your USD Fixed Deposit is now placed.

Deposit no.: {masked(num, 4, 'X')}
Principal: USD {west_group(p // 100)}.00
Rate: {pct(bps, '%')}
Value date: {dfmt(start, 'd-M-Y')}
Maturity: {dfmt(mat, 'd-M-Y')}

Emirates NBD
"""
    return dep_case("AE", "Emirates NBD <deposits@enbd-bank-mail.ae>", "Fixed Deposit placed (USD)", body, rd,
                    ["uae", "usd"], "opened", "enbd", "USD", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


def op_bob_uae():
    rd = recv_day()
    start = rd
    mat = add_months(start, 12)
    p = princ_ae(20000, 300000, 5000)
    bps = rate_ae()
    num = dep_no(14)
    body = f"""Dear Customer,

We confirm the opening of your Fixed Deposit at Bank of Baroda, Dubai Main Branch, UAE.

FD A/c: {masked(num, 4, 'X')}
Amount: {aed(p, 'AED ')}
ROI: {pct(bps, '%')}
Date of deposit: {dfmt(start, 'd/m/Y')}
Maturity date: {dfmt(mat, 'd/m/Y')}

Bank of Baroda, UAE Operations
"""
    return dep_case("AE", "Bank of Baroda UAE <uae.ops@bob-uae-mail.ae>", "Fixed Deposit opened", body, rd,
                    ["uae", "indian_bank_abroad"], "opened", "bob", "AED", country_label="AE", principal_minor=p,
                    rate_bps=bps, start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


def op_coop():
    rd = recv_day()
    start = rd
    mat = add_months(start, 13)
    p = princ_in(25000, 500000, 5000)
    bps = r.choice([725, 750, 775, 800])
    num = dep_no(15)
    body = (f"Saraswat Bank: Dear Member, your Fixed Deposit No. {masked(num, 4, 'X')} of {inr(p, 'Rs.')} "
            f"is opened on {dfmt(start, 'd/m/Y')} @ {pct(bps, '%')} for 13 months, maturing on {dfmt(mat, 'd/m/Y')}.")
    return dep_case("IN", "Saraswat Bank <alerts@saraswat-bank-mail.in>", "Deposit alert", body, rd,
                    ["coop", "sms_style"], "opened", "saraswat", "INR", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


def op_dcb_insured():
    rd = recv_day()
    start = rd
    mat = add_months(start, 36)
    p = princ_in(100000, 1000000, 10000)
    cover = min(p, 1000000 * 100)
    bps = r.choice([775, 790, 800])
    num = dep_no(14)
    body = f"""Dear {in_name()},

Your DCB Suraksha Fixed Deposit has been opened.

FD No.: {num}
Amount: {inr(p, '₹ ')}
Rate: {pct(bps, '% p.a.')}
Start date: {dfmt(start, 'd M Y')}
Maturity date: {dfmt(mat, 'd M Y')}

Your FD comes with complimentary life insurance cover equal to the deposit amount, up to {inr(cover, '₹ ')}, for the full tenure. The cover is provided under a group policy; no premium is charged to you.

DCB Bank
"""
    return dep_case("IN", "DCB Bank <deposits@dcb-bank-mail.in>", "Your Suraksha FD is open", body, rd,
                    ["private", "insurance_cover_line"], "opened", "dcb", "INR", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(mat), last4=num[-4:])


# ----------------------------------------------------------------- renewed
def rn_psu_sms(key):
    rd = recv_day()
    old_mat = rd - timedelta(days=r.randint(0, 2))
    new_mat = add_months(old_mat, 12)
    p = princ_in(20000, 900000, 1) + r.randint(0, 99)
    bps = rate_in()
    num = dep_no(11)
    m = masked(num, 4, "X", 11)
    if key == "sbi":
        body = (f"Dear Customer, Your TDR A/c {m} has been renewed for {inr(p, 'Rs.')} upto {sms_date(new_mat)} "
                f"@ {pct(bps, '%')}. -SBI")
    else:
        body = (f"Your deposit a/c {m} matured on {sms_date(old_mat)} is renewed with {inr(p, 'Rs.')} "
                f"till {sms_date(new_mat)}, ROI {pct(bps, '%')}. -UCO Bank")
    sender = "SBI" if key == "sbi" else "UCO Bank"
    return dep_case("IN", f"{sender} Alerts <alerts@{key}-bank-alerts.in>", "Deposit renewal", body, rd,
                    ["psu", "sms_style", "auto_renewed"], "renewed", key, "INR", principal_minor=p, rate_bps=bps,
                    matures_on=iso(new_mat), last4=num[-4:])


def rn_psu_bilingual(key):
    rd = recv_day()
    start = rd - timedelta(days=r.randint(0, 1))
    new_mat = add_months(start, r.choice([12, 24]))
    p = princ_in(20000, 700000, 1) + r.randint(0, 99)
    bps = rate_in()
    num = dep_no(14)
    m = masked(num, 4, "X", 10)
    a = inr(p, "Rs.")
    if key == "bob":
        body = (f"आपकी सावधि जमा {m} का नवीनीकरण {dfmt(start, 'd-m-Y')} को किया गया। "
                f"Your FD a/c {m} renewed on {dfmt(start, 'd-m-Y')} for {a} @ {pct(bps, '%')}, "
                f"new maturity date {dfmt(new_mat, 'd-m-Y')}. -Bank of Baroda")
        sender = "Bank of Baroda"
    else:
        body = (f"केनरा बैंक: जमा खाता {m} नवीनीकृत। Canara Bank: Deposit A/c {m} renewed on {dfmt(start, 'd/m/Y')} "
                f"for {a}, ROI {pct(bps, '%')}, due on {dfmt(new_mat, 'd/m/Y')}.")
        sender = "Canara Bank"
    return dep_case("IN", f"{sender} <alerts@{key}-bank-alerts.in>", "नवीनीकरण / Renewal", body, rd,
                    ["psu", "sms_style", "bilingual_hindi"], "renewed", key, "INR", principal_minor=p,
                    rate_bps=bps, start_on=iso(start), matures_on=iso(new_mat), last4=num[-4:])


def rn_hdfc_two_numbers():
    rd = recv_day()
    start = rd - timedelta(days=1)
    new_mat = add_months(start, 15)
    p = princ_in(100000, 2000000, 1) + r.randint(0, 99)
    bps = rate_in()
    old = dep_no(14)
    new = dep_no(14)
    body = f"""Dear {in_name()},

Your Fixed Deposit has been renewed as per your maturity instructions.

Old Deposit No.: {old}
New Deposit No.: {new}
Renewed amount (principal + interest): {inr(p, 'INR ')}
Rate of interest: {pct(bps, '% p.a.')}
Renewal date: {dfmt(start, 'd/m/Y')}
New maturity date: {dfmt(new_mat, 'd/m/Y')}

HDFC Bank
"""
    return dep_case("IN", "HDFC Bank <deposits@hdfc-bank-mail.in>", "Fixed Deposit renewed", body, rd,
                    ["private", "two_numbers"], "renewed", "hdfc", "INR", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(new_mat), last4=new[-4:])


def rn_auto_renew_notice_in(key):
    rd = recv_day()
    mat = rd + timedelta(days=r.randint(3, 10))
    p = princ_in(50000, 1500000, 5000)
    num = dep_no(12)
    short = {"icici": "ICICI Bank", "axis": "Axis Bank", "kotak": "Kotak Mahindra Bank"}[key]
    body = f"""Dear {in_name()},

Your Fixed Deposit no. {masked(num, 4, 'X')} of {inr(p, '₹ ')} will mature on {dfmt(mat, 'd-M-Y')}.

As per your instructions, it will be automatically renewed on maturity for the same tenure at the rate applicable on that date. No action is needed from you.

To change the maturity instruction, use net banking or the mobile app before the maturity date.

{short}
"""
    return dep_case("IN", f"{short} <deposits@{key}-bank-mail.in>", "Your FD matures soon", body, rd,
                    ["private", "auto_renewal_notice"], "renewed", key, "INR", principal_minor=p,
                    matures_on=iso(mat), last4=num[-4:], kind_alt="matured")


def rn_auto_renew_notice_ae(key):
    rd = recv_day()
    mat = rd + timedelta(days=r.randint(3, 12))
    p = princ_ae(10000, 600000, 5000)
    bps = rate_ae()
    show_rate = r.random() < 0.6
    num = dep_no(12)
    short = {"enbd": "Emirates NBD", "adcb": "ADCB", "mashreq": "Mashreq", "fab": "FAB"}[key]
    rate_line = (f"\nThe current rate for the same tenure is {pct(bps, '% p.a')}.\n" if show_rate else "")
    body = f"""Dear {ae_name()},

Your Fixed Deposit {masked(num, 4, 'X')} for {aed(p, 'AED ')} matures on {dfmt(mat, 'd M Y')} and will be renewed automatically for the same period.
{rate_line}
If you would like the funds credited to your account instead, call us or update the instruction in the app at least 2 working days before maturity.

{short}
"""
    return dep_case("AE", f"{short} <deposits@{key}-bank-mail.ae>", "Deposit maturity reminder", body, rd,
                    ["uae", "auto_renewal_notice"] + (["current_rate"] if show_rate else []), "renewed", key,
                    "AED", principal_minor=p, rate_bps=bps if show_rate else None, matures_on=iso(mat),
                    last4=num[-4:], kind_alt="matured")


def rn_uae_rollover(key):
    rd = recv_day()
    old_mat = rd - timedelta(days=r.randint(0, 2))
    months = r.choice([3, 6, 12])
    new_mat = add_months(old_mat, months)
    p = princ_ae(10000, 500000, 1) + r.randint(0, 99)
    bps = rate_ae()
    num = dep_no(12)
    short = {"mashreq": "Mashreq", "rak": "RAKBANK", "cbd": "CBD"}[key]
    body = f"""Dear Customer,

Your deposit {masked(num, 4, 'X')} matured on {dfmt(old_mat, 'd-M-Y')} and has been rolled over for {months} months.

New principal: {aed(p, 'AED ')}
Rate: {pct(bps, '%')}
New maturity date: {dfmt(new_mat, 'd-M-Y')}

{short}
"""
    return dep_case("AE", f"{short} <deposits@{key}-bank-mail.ae>", "Deposit rollover advice", body, rd,
                    ["uae", "rollover"], "renewed", key, "AED", principal_minor=p, rate_bps=bps,
                    matures_on=iso(new_mat), last4=num[-4:])


def rn_islamic(key):
    rd = recv_day()
    start = rd - timedelta(days=r.randint(0, 1))
    new_mat = add_months(start, r.choice([3, 6, 12]))
    p = princ_ae(10000, 400000, 1) + r.randint(0, 99)
    bps = rate_ae()
    num = dep_no(12)
    short = {"adib": "ADIB", "dib": "Dubai Islamic Bank"}[key]
    body = f"""Dear {ae_name()},

Your term investment {num} has been renewed.

Renewed investment amount: {aed(p, 'AED ')}
Expected profit rate: {pct(bps, '% p.a.')}
Renewal date: {dfmt(start, 'd M Y')}
Next maturity: {dfmt(new_mat, 'd M Y')}

{short}
"""
    return dep_case("AE", f"{short} <investments@{key}-mail.ae>", "Term investment renewed", body, rd,
                    ["uae", "islamic", "expected_profit"], "renewed", key, "AED", principal_minor=p,
                    rate_bps=bps, start_on=iso(start), matures_on=iso(new_mat), last4=num[-4:])


def rn_nbfc():
    rd = recv_day()
    start = rd
    new_mat = add_months(start, 24)
    p = princ_in(25000, 800000, 1) + r.randint(0, 99)
    bps = r.choice([780, 805, 830, 840])
    num = f"FD{nz_digits(9)}"
    body = f"""Dear {in_name()},

Your Bajaj Finance Fixed Deposit has been renewed successfully.

New FD number: {num}
Renewed amount: {inr(p, 'Rs. ')}
ROI: {pct(bps, '% p.a.')}
Renewal date: {dfmt(start, 'd/m/Y')}
Maturity date: {dfmt(new_mat, 'd/m/Y')}

Bajaj Finance Limited
"""
    return dep_case("IN", "Bajaj Finance <fd@bajaj-mail.in>", "FD renewal confirmation", body, rd,
                    ["nbfc", "corporate_fd"], "renewed", "bajaj", "INR", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(new_mat), last4=last4(num))


def rn_private_short(key):
    rd = recv_day()
    start = rd
    new_mat = add_months(start, 12)
    p = princ_in(20000, 600000, 1) + r.randint(0, 99)
    bps = rate_in() if key == "federal" else r.choice([800, 825, 850])
    num = dep_no(14)
    short = {"federal": "Federal Bank", "equitas": "Equitas SFB"}[key]
    body = (f"{short}: Your FD A/c XX{num[-4:]} is renewed on {dfmt(start, 'd-M-Y')} for {inr(p, 'Rs.')} "
            f"at {pct(bps, '%')}. New maturity {dfmt(new_mat, 'd-M-Y')}.")
    return dep_case("IN", f"{short} <alerts@{key}-bank-alerts.in>", "FD renewed", body, rd,
                    ["private" if key == "federal" else "sfb", "sms_style"], "renewed", key, "INR",
                    principal_minor=p, rate_bps=bps, start_on=iso(start), matures_on=iso(new_mat), last4=num[-4:])


def rn_union_email():
    rd = recv_day()
    start = rd - timedelta(days=1)
    new_mat = add_months(start, 12)
    p = princ_in(30000, 500000, 1) + r.randint(0, 99)
    bps = rate_in()
    num = dep_no(15)
    body = f"""Dear Customer,

Term Deposit Renewal Advice

Account No.        : {masked(num, 4, 'X')}
Renewal Date       : {dfmt(start, 'd.m.Y')}
Renewed Amount     : {inr(p, 'Rs.')}
Rate of Interest   : {pct(bps, '%')}
Maturity Date      : {dfmt(new_mat, 'd.m.Y')}

Union Bank of India
(This is a system generated advice and needs no signature.)
"""
    return dep_case("IN", "Union Bank of India <advice@union-bank-alerts.in>", "Term Deposit Renewal Advice", body,
                    rd, ["psu", "advice", "dot_dates"], "renewed", "union", "INR", principal_minor=p, rate_bps=bps,
                    start_on=iso(start), matures_on=iso(new_mat), last4=num[-4:])


# ----------------------------------------------------------------- matured
def interest_on(p, lo=0.04, hi=0.22):
    return round(p * r.uniform(lo, hi))


def mt_psu_sms(key):
    rd = recv_day()
    mat = rd - timedelta(days=r.randint(0, 1))
    p = princ_in(20000, 800000, 5000)
    ma = p + interest_on(p)
    num = dep_no(11)
    sb = dep_no(11)
    if key == "sbi":
        body = (f"Your FD A/c XXXXXXX{num[-4:]} matured on {sms_date(mat)}. Maturity proceeds of {inr(ma, 'Rs.')} "
                f"credited to SB A/c XXXXXXX{sb[-4:]}. -SBI")
        exp = dict(matures_on=iso(mat), maturity_amount_minor=ma)
    elif key == "pnb":
        body = (f"TD A/c XX{num[-4:]} closed on maturity on {sms_date(mat)}. Rs {ind_group(ma // 100)}.{ma % 100:02d} "
                f"transferred to A/c XX{sb[-4:]}. -PNB")
        exp = dict(matures_on=iso(mat), maturity_amount_minor=ma)
    else:
        body = (f"Dear Customer, your Term Deposit {masked(num, 4, 'X')} of {inr(p, 'Rs.')} has matured on "
                f"{sms_date(mat)}. Maturity value {inr(ma, 'Rs.')} credited to your account XX{sb[-4:]}. -Bank of Maharashtra")
        exp = dict(principal_minor=p, matures_on=iso(mat), maturity_amount_minor=ma)
    sender = {"sbi": "SBI", "pnb": "PNB", "mahabank": "Bank of Maharashtra"}[key]
    return dep_case("IN", f"{sender} Alerts <alerts@{key}-bank-alerts.in>", "Maturity credit", body, rd,
                    ["psu", "sms_style", "maturity_credit", "two_accounts"], "matured", key, "INR",
                    last4=num[-4:], **exp)


def mt_psu_bilingual(key):
    rd = recv_day()
    mat = rd
    p = princ_in(20000, 500000, 5000)
    ma = p + interest_on(p)
    num = dep_no(14)
    a = inr(ma, "Rs ")
    if key == "canara":
        body = (f"केनरा बैंक: आपकी जमा {masked(num, 4, 'X', 10)} परिपक्व हो गई है। "
                f"Canara Bank: Your deposit {masked(num, 4, 'X', 10)} matured on {dfmt(mat, 'd/m/Y')}; "
                f"maturity value {a} credited to your SB account.")
        sender = "Canara Bank"
    else:
        body = (f"इंडियन ओवरसीज़ बैंक: सावधि जमा {masked(num, 4, 'X', 10)} परिपक्व। "
                f"IOB: TD {masked(num, 4, 'X', 10)} matured on {dfmt(mat, 'd-m-Y')}. Amount {a} paid to SB a/c.")
        sender = "Indian Overseas Bank"
    return dep_case("IN", f"{sender} <alerts@{key}-bank-alerts.in>", "परिपक्वता / Maturity", body, rd,
                    ["psu", "sms_style", "bilingual_hindi"], "matured", key, "INR", matures_on=iso(mat),
                    maturity_amount_minor=ma, last4=num[-4:])


def mt_uae(key):
    rd = recv_day()
    mat = rd - timedelta(days=r.randint(0, 1))
    p = princ_ae(10000, 500000, 5000)
    ma = p + amt(100, 12000, paise=0.9)
    num = dep_no(12)
    short = {"enbd": "Emirates NBD", "rak": "RAKBANK", "cbd": "CBD", "fab": "FAB", "nbf": "NBF"}[key]
    body = f"""Dear {ae_name()},

Your Fixed Deposit {masked(num, 4, 'X')} has matured on {dfmt(mat, 'd/m/Y')}.

Principal: {aed(p, 'AED ')}
Interest: {aed(ma - p, 'AED ')}
Total credited to your account ending {digits(4)}: {aed(ma, 'AED ')}

Thank you for banking with {short}.
"""
    return dep_case("AE", f"{short} <deposits@{key}-bank-mail.ae>", "Fixed Deposit matured", body, rd,
                    ["uae", "maturity_credit"], "matured", key, "AED", principal_minor=p, matures_on=iso(mat),
                    maturity_amount_minor=ma, last4=num[-4:])


def mt_islamic(key):
    rd = recv_day()
    mat = rd
    p = princ_ae(10000, 400000, 5000)
    profit = amt(90, 9000, paise=0.9)
    num = dep_no(12)
    short = {"adib": "ADIB", "ei": "Emirates Islamic"}[key]
    body = f"""Dear {ae_name()},

Your {('Mudaraba term investment' if key == 'adib' else 'Wakala deposit')} {num} matured on {dfmt(mat, 'd M Y')}.

Investment amount: {aed(p, 'AED ')}
Actual profit: {aed(profit, 'AED ')}
Total paid to your account: {aed(p + profit, 'AED ')}

{short}
"""
    return dep_case("AE", f"{short} <investments@{key}-mail.ae>", "Investment matured", body, rd,
                    ["uae", "islamic", "actual_profit"], "matured", key, "AED", principal_minor=p,
                    matures_on=iso(mat), maturity_amount_minor=p + profit, last4=num[-4:])


def mt_nbfc(key):
    rd = recv_day()
    mat = rd - timedelta(days=r.randint(0, 2))
    p = princ_in(25000, 800000, 5000)
    ma = p + interest_on(p)
    num = f"{nz_digits(10)}"
    short = bank(key)[0]
    body = f"""Dear Investor,

Your Fixed Deposit {num} has matured on {dfmt(mat, 'd-M-Y')} and the maturity amount of {inr(ma, 'Rs. ')} has been paid to your registered bank account by NEFT.

{short}
"""
    return dep_case("IN", f"{short} <fd@{key}-mail.in>", "FD maturity payout", body, rd,
                    ["nbfc", "maturity_credit"], "matured", key, "INR", matures_on=iso(mat),
                    maturity_amount_minor=ma, last4=num[-4:])


def mt_fcnr():
    rd = recv_day()
    mat = rd
    p = r.randrange(5000, 60000, 500) * 100
    ma = p + r.randrange(200, 3000) * 100 + r.randint(0, 99)
    num = dep_no(14)
    body = f"""Dear {in_name()},

Your FCNR (B) deposit {masked(num, 4, 'X')} has matured on {dfmt(mat, 'd-M-Y')}.

Principal: USD {west_group(p // 100)}.00
Maturity value: USD {west_group(ma // 100)}.{ma % 100:02d}

As per your instruction, the proceeds are credited to your NRE account.

ICICI Bank NRI Services
"""
    return dep_case("IN", "ICICI Bank NRI <nri@icici-bank-mail.in>", "FCNR deposit matured", body, rd,
                    ["private", "fcnr", "usd"], "matured", "icici", "USD", principal_minor=p, matures_on=iso(mat),
                    maturity_amount_minor=ma, last4=num[-4:])


def mt_with_tds(key):
    rd = recv_day()
    mat = rd - timedelta(days=1)
    p = princ_in(100000, 2000000, 5000)
    intr = amt(8000, 150000)
    tds = intr // 10
    num = dep_no(12)
    short = {"axis": "Axis Bank", "kotak": "Kotak Mahindra Bank", "icici": "ICICI Bank"}[key]
    body = f"""Dear {in_name()},

Your Fixed Deposit {masked(num, 4, 'X')} matured on {dfmt(mat, 'd/m/Y')}.

Principal amount       : {inr(p, '₹ ')}
Interest earned        : {inr(intr, '₹ ')}
Gross maturity amount  : {inr(p + intr, '₹ ')}
TDS deducted           : {inr(tds, '₹ ')}
Net amount credited    : {inr(p + intr - tds, '₹ ')}

{short}
"""
    return dep_case("IN", f"{short} <deposits@{key}-bank-mail.in>", "FD maturity proceeds credited", body, rd,
                    ["private", "tds", "gross_and_net"], "matured", key, "INR", principal_minor=p,
                    matures_on=iso(mat), maturity_amount_minor=p + intr, last4=num[-4:])


def mt_overdue():
    rd = recv_day()
    mat = rd - timedelta(days=r.randint(5, 20))
    p = princ_in(20000, 300000, 5000)
    num = dep_no(12)
    body = f"""Dear Customer,

Your Fixed Deposit {masked(num, 4, 'X')} of {inr(p, 'Rs. ')} matured on {dfmt(mat, 'd-M-Y')} and has not been renewed or paid, as there was no maturity instruction on record.

Matured deposits that are not claimed earn interest only at the savings rate. Please visit your branch or use net banking to renew or close it.

Bank of India
"""
    return dep_case("IN", "Bank of India <deposits@boi-bank-alerts.in>", "Matured deposit pending", body, rd,
                    ["psu", "overdue"], "matured", "boi", "INR", principal_minor=p, matures_on=iso(mat),
                    last4=num[-4:])


def mt_private_email(key):
    rd = recv_day()
    mat = rd
    p = princ_in(50000, 1500000, 5000)
    ma = p + interest_on(p)
    num = dep_no(14)
    short = {"idfc": "IDFC FIRST Bank", "hdfc": "HDFC Bank"}[key]
    body = f"""Hello {first(in_name())},

Your FD ending {num[-4:]} has matured today, {dfmt(mat, 'd MM Y')}.
Maturity amount of {inr(ma, '₹')} has been credited to your savings account.

Want to grow it again? Book a new FD in the app in under a minute.

{short}
"""
    return dep_case("IN", f"{short} <deposits@{key}-bank-mail.in>", "Your FD has matured", body, rd,
                    ["private", "maturity_credit", "upsell_line"], "matured", key, "INR", matures_on=iso(mat),
                    maturity_amount_minor=ma, last4=num[-4:])


def mt_sfb():
    rd = recv_day()
    mat = rd
    p = princ_in(10000, 300000, 1000)
    ma = p + interest_on(p)
    num = dep_no(14)
    body = (f"Ujjivan SFB: Your FD a/c XXXX{num[-4:]} has matured on {dfmt(mat, 'd/m/Y')}. "
            f"{inr(ma, 'Rs.')} credited to your SB a/c. Reinvest at up to 8.25% p.a. Ujjivan.")
    return dep_case("IN", "Ujjivan SFB <alerts@ujjivan-sfb-mail.in>", "FD matured", body, rd,
                    ["sfb", "sms_style", "upsell_rate"], "matured", "ujjivan", "INR", matures_on=iso(mat),
                    maturity_amount_minor=ma, last4=num[-4:])


def mt_coop():
    rd = recv_day()
    mat = rd - timedelta(days=1)
    p = princ_in(25000, 400000, 5000)
    ma = p + interest_on(p)
    num = dep_no(15)
    body = f"""Dear Member,

Fixed Deposit No. {masked(num, 4, 'X')} matured on {dfmt(mat, 'd/m/Y')}.
Deposit amount: {inr(p, 'Rs.')}
Maturity amount: {inr(ma, 'Rs.')}
Credited to your savings account as per your instruction.

The Cosmos Co-operative Bank Ltd.
"""
    return dep_case("IN", "Cosmos Bank <alerts@cosmos-bank-mail.in>", "Deposit matured", body, rd,
                    ["coop"], "matured", "cosmos", "INR", principal_minor=p, matures_on=iso(mat),
                    maturity_amount_minor=ma, last4=num[-4:])


# ------------------------------------------------------------------ closed
def cl_netbanking(key):
    rd = recv_day()
    p = princ_in(50000, 1500000, 5000)
    contract = rate_in()
    applied = contract - r.choice([50, 100, 125])
    two = r.random() < 0.5
    num = dep_no(12)
    proceeds = p + amt(500, 30000)
    short = {"icici": "ICICI Bank", "hdfc": "HDFC Bank", "axis": "Axis Bank"}[key]
    rate_lines = (f"Contracted rate: {pct(contract, '% p.a.')}\nRate applied after premature penalty: {pct(applied, '% p.a.')}"
                  if two else f"Rate of interest: {pct(contract, '% p.a.')} (premature closure penalty of 1% applied on interest)")
    body = f"""Dear {in_name()},

Your Fixed Deposit has been closed before maturity as requested through net banking.

Deposit No.: {masked(num, 4, 'X')}
Principal: {inr(p, '₹ ')}
{rate_lines}
Closure date: {dfmt(rd, 'd-M-Y')}
Amount credited to your savings account: {inr(proceeds, '₹ ')}

{short}
"""
    return dep_case("IN", f"{short} <deposits@{key}-bank-mail.in>", "Fixed Deposit closed", body, rd,
                    ["private", "premature", "two_rates" if two else "one_rate"], "closed", key, "INR",
                    principal_minor=p, rate_bps=None if two else contract, last4=num[-4:])


def cl_psu_sms(key):
    rd = recv_day()
    p = princ_in(10000, 400000, 1000)
    proceeds = p + amt(200, 15000)
    num = dep_no(11)
    if key == "sbi":
        body = (f"Your TDR A/c XXXXXXX{num[-4:]} has been closed prematurely on {sms_date(rd)}. "
                f"{inr(proceeds, 'Rs.')} credited to your SB a/c. -SBI")
        exp = {}
    else:
        body = (f"Indian Bank: Deposit a/c ..{num[-4:]} of {inr(p, 'Rs ')} pre-closed on {sms_date(rd)}. "
                f"Net amount {inr(proceeds, 'Rs ')} transferred.")
        exp = dict(principal_minor=p)
    sender = "SBI" if key == "sbi" else "Indian Bank"
    return dep_case("IN", f"{sender} Alerts <alerts@{key}-bank-alerts.in>", "Deposit closure", body, rd,
                    ["psu", "sms_style", "premature"], "closed", key, "INR", last4=num[-4:], **exp)


def cl_uae_break(key):
    rd = recv_day()
    p = princ_ae(10000, 500000, 5000)
    pen = amt(50, 900)
    num = dep_no(12)
    short = {"adcb": "ADCB", "fab": "FAB", "mashreq": "Mashreq"}[key]
    body = f"""Dear {ae_name()},

As requested, your Fixed Deposit {masked(num, 4, 'X')} of {aed(p, 'AED ')} has been broken before maturity on {dfmt(rd, 'd M Y')}.

Early withdrawal charge: {aed(pen, 'AED ')}
The proceeds have been credited to your account.

{short}
"""
    return dep_case("AE", f"{short} <deposits@{key}-bank-mail.ae>", "Premature withdrawal of deposit", body, rd,
                    ["uae", "premature", "penalty"], "closed", key, "AED", principal_minor=p, last4=num[-4:])


def cl_nbfc():
    rd = recv_day()
    p = princ_in(25000, 500000, 5000)
    num = f"{nz_digits(10)}"
    body = f"""Dear Investor,

Your request for premature withdrawal of Fixed Deposit {num} (deposit amount {inr(p, 'Rs. ')}) has been processed on {dfmt(rd, 'd/m/Y')}. Interest has been recalculated at the rate for the period the deposit has run, less 1%.

Shriram Finance Limited
"""
    return dep_case("IN", "Shriram Finance <fd@shriram-mail.in>", "Premature withdrawal processed", body, rd,
                    ["nbfc", "premature"], "closed", "shriram", "INR", principal_minor=p, last4=num[-4:])


def cl_islamic():
    rd = recv_day()
    p = princ_ae(10000, 300000, 5000)
    num = dep_no(12)
    body = f"""Dear {ae_name()},

Your term deposit {num} for {aed(p, 'AED ')} has been closed before its maturity date at your request on {dfmt(rd, 'd/m/Y')}. As per the terms, profit is paid only for completed months at the reduced rate.

Dubai Islamic Bank
"""
    return dep_case("AE", "Dubai Islamic Bank <investments@dib-mail.ae>", "Early closure of term deposit", body, rd,
                    ["uae", "islamic", "premature"], "closed", "dib", "AED", principal_minor=p, last4=num[-4:])


def cl_bilingual():
    rd = recv_day()
    p = princ_in(10000, 300000, 1000)
    num = dep_no(14)
    m = masked(num, 4, "X", 10)
    body = (f"बैंक ऑफ़ बड़ौदा: सावधि जमा {m} समय से पहले बंद की गई। "
            f"Bank of Baroda: FD a/c {m} of {inr(p, 'Rs.')} closed before maturity on {dfmt(rd, 'd-m-Y')}. "
            f"Proceeds credited to your SB a/c.")
    return dep_case("IN", "Bank of Baroda <alerts@bob-bank-alerts.in>", "समय पूर्व बंद / Premature closure", body, rd,
                    ["psu", "sms_style", "bilingual_hindi", "premature"], "closed", "bob", "INR", principal_minor=p,
                    last4=num[-4:])


def cl_sfb():
    rd = recv_day()
    p = princ_in(10000, 300000, 1000)
    bps = r.choice([800, 850, 875])
    num = dep_no(14)
    body = f"""Hi {first(in_name())},

Your FD ****{num[-4:]} has been closed before maturity.

FD amount: {inr(p, '₹')}
Booked rate: {pct(bps, '%')}
Closed on: {dfmt(rd, 'M d, Y')}
Money will reach your savings account in a few minutes.

AU Small Finance Bank
"""
    return dep_case("IN", "AU Small Finance Bank <care@au-sfb-mail.in>", "FD closed", body, rd,
                    ["sfb", "premature", "one_rate"], "closed", "au", "INR", principal_minor=p, rate_bps=bps,
                    last4=num[-4:])


# =================================================================
# FD hard negatives
# =================================================================
def fneg(source, country, frm, subject, body, tags):
    return case(country, frm, subject, body, recv_day(), tags, None, source)


def f_rate_card(v):
    if v == 0:
        body = """Revised interest rates on domestic term deposits (below Rs. 3 crore), effective 15.12.2026

7 days to 45 days            3.50%
46 days to 179 days          5.50%
180 days to 210 days         6.25%
1 year to less than 2 years  6.80%
444 days (special)           7.10%
2 years to less than 3 years 7.00%
Senior citizens: additional 0.50%

State Bank of India"""
        return fneg("fneg_rate_card", "IN", "SBI <info@sbi-bank-alerts.in>", "Revised term deposit rates", body,
                    ["rate_card", "psu"])
    if v == 1:
        body = """Fixed Deposit rates, AED, effective 1 December 2026

1 month: 3.25% | 3 months: 3.75% | 6 months: 4.00% | 12 months: 4.25%
Minimum deposit AED 10,000. Rates for new deposits and renewals only.

Mashreq"""
        return fneg("fneg_rate_card", "AE", "Mashreq <offers@mashreq-bank-mail.ae>", "Our latest deposit rates", body,
                    ["rate_card", "uae"])
    body = """Bajaj Finance FD rates from 1 January 2027

12 months 7.40% | 24 months 7.55% | 36 to 60 months 8.15%
Senior citizens up to 8.40% p.a. Minimum deposit Rs. 15,000.

Invest online in 5 minutes."""
    return fneg("fneg_rate_card", "IN", "Bajaj Finance <offers@bajaj-mail.in>", "New FD rates", body,
                ["rate_card", "nbfc", "marketing"])


def f_interest_cert(v):
    if v == 0:
        body = f"""Interest certificate for FY 2025-26 (01-04-2025 to 31-03-2026)

Customer ID: {nz_digits(9)}
Deposit A/c     Principal        Interest paid/accrued   TDS
XXXXXX{digits(4)}      2,00,000.00      14,215.00               1,421.00
XXXXXX{digits(4)}      1,50,000.00       9,870.00                 987.00

Canara Bank"""
        return fneg("fneg_interest_cert", "IN", "Canara Bank <certificates@canara-bank-alerts.in>",
                    "Interest certificate FY 2025-26", body, ["interest_cert", "psu"])
    body = f"""Your interest certificate is ready

The interest certificate for your deposits for the financial year 2025-26 is attached. Password: first four letters of your name and date of birth (DDMM).

Kotak Mahindra Bank"""
    return fneg("fneg_interest_cert", "IN", "Kotak Mahindra Bank <statements@kotak-bank-mail.in>",
                "Interest certificate", body, ["interest_cert", "attachment"])


def f_tds_cert(v):
    body = f"""Form 16A: TDS on interest

TDS of Rs. 2,840.00 deducted on interest on your Fixed Deposits for Q2 FY 2026-27 has been deposited with the Income Tax Department. Form 16A is attached.

PAN: XXXXX{digits(4)}X
HDFC Bank"""
    return fneg("fneg_tds_cert", "IN", "HDFC Bank <tax@hdfc-bank-mail.in>", "Form 16A for Q2", body, ["tds_cert"])


def f_15g(v):
    if v == 0:
        body = """We have received your Form 15G for FY 2026-27.

No TDS will be deducted on interest from your deposits this financial year, provided your total interest stays below the exempt limit.

Axis Bank"""
        return fneg("fneg_15g", "IN", "Axis Bank <service@axis-bank-mail.in>", "Form 15G received", body, ["15g"])
    body = """Reminder: submit Form 15H

Senior citizens whose income is below the taxable limit can submit Form 15H to avoid TDS on interest from Fixed Deposits. Submit it online in 2 minutes.

Bank of Baroda"""
    return fneg("fneg_15g", "IN", "Bank of Baroda <info@bob-bank-alerts.in>", "Submit Form 15H", body, ["15h", "psu"])


def f_ppf(v):
    if v == 0:
        body = f"""Your PPF account XXXXXX{digits(4)} has been credited with Rs. 1,50,000.00 on {dfmt(recv_day(), 'd-m-Y')}. Balance Rs. 12,84,330.00. -SBI"""
        return fneg("fneg_ppf", "IN", "SBI Alerts <alerts@sbi-bank-alerts.in>", "PPF deposit", body,
                    ["ppf", "sms_style", "psu"])
    body = """PPF interest for FY 2025-26 of Rs. 82,412.00 credited to your PPF account. Current rate 7.1% p.a.

ICICI Bank"""
    return fneg("fneg_ppf", "IN", "ICICI Bank <alerts@icici-bank-mail.in>", "PPF interest credited", body,
                ["ppf", "rate_word"])


def f_rd(v):
    if v == 0:
        num = dep_no(12)
        body = f"""Dear Customer, your Recurring Deposit A/c XX{num[-4:]} is opened for Rs. 5,000 per month for 24 months @ 6.75%. Maturity date {dfmt(add_months(recv_day(), 24), 'd/m/Y')}. -PNB"""
        return fneg("fneg_rd", "IN", "PNB Alerts <alerts@pnb-bank-alerts.in>", "RD opened", body,
                    ["rd", "sms_style", "psu", "looks_like_fd"])
    body = f"""Your RD instalment of Rs. 10,000.00 for {MONTH[11]} has been received. Instalments paid: 9 of 36.

IDFC FIRST Bank"""
    return fneg("fneg_rd", "IN", "IDFC FIRST Bank <alerts@idfc-bank-mail.in>", "RD instalment received", body,
                ["rd", "instalment"])


def f_nsc_kvp(v):
    if v == 0:
        body = """National Savings Certificate (VIII Issue)

Certificate No: NSC-23-0048812
Amount: Rs. 50,000
Date of purchase: 11-12-2026
Interest: 7.7% compounded annually, payable at maturity
Maturity date: 11-12-2031

India Post"""
        return fneg("fneg_nsc", "IN", "India Post <ebanking@indiapost-mail.in>", "NSC purchased", body,
                    ["nsc", "small_savings", "looks_like_fd"])
    body = """Kisan Vikas Patra purchased

Amount: Rs. 1,00,000
Doubles in 115 months
Date of purchase: 09-12-2026

India Post"""
    return fneg("fneg_kvp", "IN", "India Post <ebanking@indiapost-mail.in>", "KVP purchased", body,
                ["kvp", "small_savings"])


def f_scss_ssy(v):
    if v == 0:
        body = """Senior Citizens' Savings Scheme account opened

Account: SCSS/0021/4421
Deposit: Rs. 15,00,000
Rate: 8.2% p.a., interest paid quarterly
Maturity: 5 years

Bank of India"""
        return fneg("fneg_scss", "IN", "Bank of India <alerts@boi-bank-alerts.in>", "SCSS account opened", body,
                    ["scss", "small_savings", "looks_like_fd"])
    body = """Sukanya Samriddhi Yojana: deposit of Rs. 50,000 received for account XXXX2210. Thank you. -Union Bank"""
    return fneg("fneg_ssy", "IN", "Union Bank <alerts@union-bank-alerts.in>", "SSY deposit", body, ["ssy", "small_savings"])


def f_otp(v):
    code = nz_digits(6)
    opts = [
        ("IN", "ICICI Bank <otp@icici-bank-mail.in>", "OTP",
         f"{code} is the OTP to book your Fixed Deposit of Rs 2,00,000.00 in iMobile. Valid for 5 minutes. Do not share it with anyone. -ICICI Bank"),
        ("AE", "ADCB <otp@adcb-bank-mail.ae>", "One time password",
         f"Your OTP to break Fixed Deposit ending 4471 is {code}. If you did not request this, call 600 50 2030 immediately."),
        ("IN", "SBI <otp@sbi-bank-alerts.in>", "OTP for YONO",
         f"Dear Customer, OTP for e-TDR/e-STDR creation is {code}. Do not share it with anyone. -SBI"),
    ]
    c, f, s, b = opts[v]
    return fneg("fneg_otp", c, f, s, b, ["otp", "fd_words"])


def f_loan_card(v):
    if v == 0:
        body = f"""Your personal loan of AED 85,000 is approved.

Rate: 6.49% flat p.a.
Tenure: 48 months
EMI: AED 2,232
First EMI date: 25 January 2027

Emirates NBD"""
        return fneg("fneg_loan", "AE", "Emirates NBD <loans@enbd-bank-mail.ae>", "Loan approved", body,
                    ["loan", "uae", "rate_word"])
    if v == 1:
        body = f"""Your ICICI Bank Coral Credit Card statement

Total amount due: Rs. 18,420.75
Minimum due: Rs. 920.00
Due date: 05/01/2027
Card ending {digits(4)}"""
        return fneg("fneg_card_statement", "IN", "ICICI Bank Credit Cards <statements@icici-bank-mail.in>",
                    "Credit card statement", body, ["statement", "card"])
    body = f"""Get a credit card against your Fixed Deposit

No income proof needed. Credit limit up to 90% of your FD. Your FD keeps earning interest.

Apply now. IDFC FIRST Bank"""
    return fneg("fneg_secured_card", "IN", "IDFC FIRST Bank <offers@idfc-bank-mail.in>", "Card against FD", body,
                ["secured_card", "marketing", "fd_words"])


def f_loan_against_fd(v):
    body = f"""Overdraft against Fixed Deposit sanctioned

Limit: Rs. 1,80,000 (90% of your FD XXXX{digits(4)})
Rate: FD rate + 1%
Limit valid till: maturity of the deposit

Federal Bank"""
    return fneg("fneg_loan_against_fd", "IN", "Federal Bank <loans@federal-bank-mail.in>", "OD against FD sanctioned",
                body, ["loan_against_fd", "fd_words"])


def f_sb_interest(v):
    if v == 0:
        body = f"""Interest of Rs. 1,248.00 credited to your Savings A/c XX{digits(4)} for the quarter ending 30-Nov-2026. -Kotak Bank"""
        return fneg("fneg_sb_interest", "IN", "Kotak Bank <alerts@kotak-bank-mail.in>", "Interest credited", body,
                    ["sb_interest", "sms_style"])
    body = """Profit of AED 184.22 has been credited to your Mudaraba savings account for November 2026 at an expected profit rate of 1.10% p.a.

Dubai Islamic Bank"""
    return fneg("fneg_savings_profit", "AE", "Dubai Islamic Bank <alerts@dib-mail.ae>", "Profit credited", body,
                ["savings_profit", "islamic", "uae"])


def f_fd_interest_payout(v):
    if v == 0:
        body = f"""Monthly interest of Rs. 3,418.00 on your FD XXXX{digits(4)} has been credited to your savings account. -Bank of Baroda"""
        return fneg("fneg_fd_interest_payout", "IN", "Bank of Baroda <alerts@bob-bank-alerts.in>", "FD interest credited",
                    body, ["fd_interest_payout", "sms_style"])
    body = f"""Quarterly interest of AED 2,140.55 on your Fixed Deposit {digits(4)} has been credited to your current account.

RAKBANK"""
    return fneg("fneg_fd_interest_payout", "AE", "RAKBANK <alerts@rak-bank-mail.ae>", "Interest paid", body,
                ["fd_interest_payout", "uae"])


def f_security_deposit(v):
    if v == 0:
        body = """Your DEWA security deposit of AED 2,000.00 has been refunded to your account following the closure of your premise account.

DEWA"""
        return fneg("fneg_security_deposit", "AE", "DEWA <noreply@dewa-mail.ae>", "Security deposit refund", body,
                    ["security_deposit", "uae"])
    body = """Tenancy renewal

Your security deposit of AED 7,500 will carry over to the renewed tenancy contract starting 01/02/2027. Please send 4 post-dated cheques for the rent.

Asteco Property Management"""
    return fneg("fneg_security_deposit", "AE", "Asteco <leasing@asteco-mail.ae>", "Tenancy renewal", body,
                ["security_deposit", "renewal_word", "uae"])


def f_cash_cheque(v):
    if v == 0:
        body = f"""Cash deposit of Rs. 25,000.00 in A/c XX{digits(4)} at CDM, Koramangala on {dfmt(recv_day(), 'd-m-Y')}. Avl bal Rs. 1,04,233.10. -Canara Bank"""
        return fneg("fneg_cash_deposit", "IN", "Canara Bank <alerts@canara-bank-alerts.in>", "Cash deposit", body,
                    ["cash_deposit", "sms_style"])
    body = """Cheque no. 004412 for AED 12,000.00 deposited in your account is cleared.

FAB"""
    return fneg("fneg_cheque_deposit", "AE", "FAB <alerts@fab-bank-mail.ae>", "Cheque cleared", body,
                ["cheque_deposit", "uae"])


def f_salary(v):
    body = f"""Your account XXXX{digits(4)} has been credited with AED 24,500.00 (SALARY DEC 2026). Available balance AED 38,112.40.

ADCB"""
    return fneg("fneg_salary_credit", "AE", "ADCB <alerts@adcb-bank-mail.ae>", "Account credited", body,
                ["salary", "uae"])


def f_broker_funds(v):
    body = """Funds added

Rs. 50,000.00 has been added to your Zerodha trading account via UPI. Available margin: Rs. 52,318.40.

Zerodha"""
    return fneg("fneg_broker_funds", "IN", "Zerodha <funds@zerodha-mail.in>", "Funds added successfully", body,
                ["broker", "deposit_word_absent"])


def f_hotel_deposit(v):
    body = """Booking confirmed

Atlantis The Palm, 2 nights, 30 Dec 2026 to 1 Jan 2027
Deposit paid: AED 1,500.00 (refundable at check-out)
Balance due at hotel: AED 4,320.00"""
    return fneg("fneg_hotel_deposit", "AE", "Booking.com <noreply@booking-mail.ae>", "Your booking is confirmed", body,
                ["deposit_word", "travel"])


def f_corp_fd_ad(v):
    if v == 0:
        body = """Earn up to 8.60% p.a. with Shriram Fixed Deposits

Rated CRISIL AA+/Stable. Extra 0.50% for senior citizens and 0.10% for women depositors. Invest online in minutes.

Shriram Finance Limited"""
        return fneg("fneg_corporate_fd_ad", "IN", "Shriram Finance <offers@shriram-mail.in>", "Higher returns on your savings",
                    body, ["marketing", "nbfc"])
    body = """Your money deserves more: book a 444 day FD at 7.30% p.a.

Use the YONO app: no paperwork, no branch visit."""
    return fneg("fneg_fd_marketing", "IN", "SBI <offers@sbi-bank-alerts.in>", "Special FD rate for you", body,
                ["marketing", "psu"])


def f_fd_marketing_ae(v):
    body = """Lock in 4.25% for 12 months

Open a Fixed Deposit in the app from AED 10,000. Interest paid at maturity.

Wio Bank"""
    return fneg("fneg_fd_marketing", "AE", "Wio <hello@wio-mail.ae>", "Lock in a great rate", body,
                ["marketing", "uae", "digital"])


def f_calculator(v):
    body = """Your FD calculation

Deposit: Rs. 5,00,000
Tenure: 3 years
Rate: 7.25% compounded quarterly
Estimated maturity amount: Rs. 6,20,350

This is an illustration only. Book now to lock this rate.

Groww"""
    return fneg("fneg_calculator", "IN", "Groww <noreply@groww-mail.in>", "Your FD calculation", body,
                ["calculator", "illustration"])


def f_statement_summary(v):
    body = f"""Monthly statement, November 2026

Savings account XXXX{digits(4)}: closing balance Rs. 2,18,410.20
Fixed deposits: 3 deposits, total principal Rs. 9,50,000.00
Recurring deposits: 1, balance Rs. 60,000.00

Download the detailed statement from net banking.

HDFC Bank"""
    return fneg("fneg_statement_summary", "IN", "HDFC Bank <statements@hdfc-bank-mail.in>",
                "Your monthly statement", body, ["statement", "fd_words"])


def f_dicgc(v):
    body = """Your deposits are insured

Deposits in savings, current, fixed and recurring accounts are insured by DICGC up to Rs. 5 lakh per depositor per bank, including principal and interest.

Reserve Bank of India (RBI Kehta Hai)"""
    return fneg("fneg_dicgc", "IN", "RBI Kehta Hai <awareness@rbi-mail.in>", "Know your deposit insurance", body,
                ["dicgc", "regulator"])


def f_nomination_kyc(v):
    if v == 0:
        body = """Add a nominee to your deposits

Your Fixed Deposits and savings account do not have a nominee. Add one in 2 minutes in net banking.

Union Bank of India"""
        return fneg("fneg_nomination", "IN", "Union Bank <service@union-bank-alerts.in>", "Add a nominee", body,
                    ["nomination", "psu"])
    body = """Your Emirates ID on our records has expired. Please update it within 30 days to avoid restrictions on your accounts and deposits.

Emirates Islamic"""
    return fneg("fneg_kyc", "AE", "Emirates Islamic <service@ei-mail.ae>", "Update your Emirates ID", body,
                ["kyc", "uae"])


def f_booking_pending(v):
    if v == 0:
        body = """Your Fixed Deposit request is received

Request no: FDR-2026-118842
Amount: Rs. 3,00,000
Your deposit will be booked once the funds from your linked account are realised. We will send the deposit advice after booking.

AU Small Finance Bank"""
        return fneg("fneg_booking_pending", "IN", "AU Small Finance Bank <care@au-sfb-mail.in>", "FD request received",
                    body, ["booking_pending", "sfb"])
    body = """We could not open your Fixed Deposit

Your request for a deposit of AED 50,000.00 could not be completed because of insufficient balance. No amount was debited.

CBD"""
    return fneg("fneg_booking_failed", "AE", "CBD <deposits@cbd-bank-mail.ae>", "Deposit not opened", body,
                ["booking_failed", "uae"])


def f_tbill_debt(v):
    if v == 0:
        body = """RBI Retail Direct: allotment confirmation

Security: 364 DTB 03122027
Face value: Rs. 1,00,000
Price: 93.1820
Settlement date: 05-12-2026"""
        return fneg("fneg_tbill", "IN", "RBI Retail Direct <noreply@rbiretaildirect-mail.in>", "Allotment confirmation",
                    body, ["tbill", "government"])
    body = """Your SIP of Rs. 10,000 in HDFC Corporate Bond Fund - Direct Growth has been processed. Units allotted: 312.448 at NAV 32.0052.

CAMS"""
    return fneg("fneg_debt_fund", "IN", "CAMS <donotreply@camsonline-mail.in>", "SIP processed", body,
                ["debt_fund", "mf"])


def f_gold_deposit(v):
    body = """Gold Monetisation Scheme: deposit certificate

Gold deposited: 52.300 grams (999 purity)
Tenure: Medium Term Government Deposit, 7 years
Interest: 2.25% p.a.

State Bank of India"""
    return fneg("fneg_gold_deposit", "IN", "SBI <gms@sbi-bank-alerts.in>", "Gold deposit certificate", body,
                ["gold", "government", "looks_like_fd"])


def f_crypto_deposit(v):
    body = """Deposit successful

Your deposit of 500.00 USDT has been credited to your spot wallet.

Binance"""
    return fneg("fneg_crypto_deposit", "AE", "Binance <do-not-reply@binance-mail.ae>", "Deposit successful", body,
                ["crypto", "deposit_word"])


def f_bank_otp_login(v):
    code = nz_digits(6)
    body = f"""{code} is your one-time password to log in to Mashreq Online. It expires in 3 minutes."""
    return fneg("fneg_otp", "AE", "Mashreq <otp@mashreq-bank-mail.ae>", "OTP", body, ["otp", "uae"])


def f_mf_maturity(v):
    body = """Your Fixed Maturity Plan has matured

Scheme: Aditya Birla Sun Life Fixed Term Plan Series XY (1099 days)
Maturity date: 14-12-2026
Redemption amount: Rs. 1,31,880.24 credited to your bank account.

KFintech"""
    return fneg("fneg_fmp", "IN", "KFintech <noreply@kfintech-mail.in>", "FMP maturity", body,
                ["fmp", "maturity_word"])


def f_sukuk(v):
    body = """Allotment: UAE Treasury Sukuk (T-Sukuk), 3 year

Nominal: AED 25,000
Profit rate: 4.10% p.a., paid semi-annually
Maturity: 10 December 2029

Ministry of Finance, via your bank"""
    return fneg("fneg_sukuk", "AE", "FAB Securities <securities@fab-bank-mail.ae>", "Sukuk allotment", body,
                ["sukuk", "uae", "looks_like_fd"])


def f_ncd(v):
    body = """NCD allotment advice

Issue: 9.10% Secured NCDs of Muthoot Finance, Series IV
Allotted: 100 NCDs of Rs. 1,000 each
Interest: annual
Maturity: 24 months from the date of allotment

Your NCDs will be credited to your demat account."""
    return fneg("fneg_ncd", "IN", "Registrar <ncd@linkintime-mail.in>", "NCD allotment", body, ["ncd", "bond"])


def f_sweep_promo(v):
    body = """Make idle money work: switch on auto sweep

Balances above Rs. 50,000 move into a deposit that earns FD rates, and come back when you need them. No lock-in.

Kotak Mahindra Bank (ActivMoney)"""
    return fneg("fneg_sweep_promo", "IN", "Kotak Mahindra Bank <offers@kotak-bank-mail.in>", "Earn more on idle money",
                body, ["marketing", "sweep"])


# =================================================================
# Depository CAS statements
# =================================================================
def isin(body11):
    """ISIN with a valid check digit (ISO 6166, Luhn over letters as numbers)."""
    ds = "".join(str(int(c, 36)) for c in body11)
    total = 0
    for i, ch in enumerate(reversed(ds)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return body11 + str((10 - total % 10) % 10)


def rnd_issuer():
    return "".join(r.choice("0123456789") for _ in range(3)) + r.choice("ABCDEFGHJKLMNPQRSTUVWXYZ")


def eq_isin():
    return isin(f"INE{rnd_issuer()}01{r.randint(0, 9)}{r.choice('0123456789')}")


def ncd_isin(sub=False):
    return isin(f"INE{rnd_issuer()}{'08' if sub else '07'}{r.choice('ABCDEFGHJKLMNPQRSTUVWXYZ0123456789')}{r.randint(0, 9)}")


def mf_isin():
    return isin(f"INF{rnd_issuer()}{r.choice('01')}{r.randint(1, 9)}{r.choice('ABCDEFGHJK')}{r.randint(0, 9)}")


def gsec_isin(year):
    return isin(f"IN0020{year % 100:02d}{r.randint(0, 9)}{r.randint(0, 9)}{r.randint(0, 9)}")


def sdl_isin(state_code, year):
    return isin(f"IN{state_code}20{year % 100:02d}{r.randint(0, 9)}{r.randint(0, 9)}{r.randint(0, 9)}")


def tbill_isin(year):
    return isin(f"IN0020{year % 100:02d}{r.choice('XYZ')}{r.randint(0, 9)}{r.randint(0, 9)}")


def money2(minor):
    return f"{ind_group(minor // 100)}.{minor % 100:02d}"


def price2(minor):
    return f"{ind_group(minor // 100)}.{minor % 100:02d}"


def val(units, price_minor):
    return round(units * price_minor)


CDSL_MON = ["JA", "FB", "MR", "AP", "MY", "JN", "JL", "AG", "SP", "OT", "NV", "DC"]


def cas_header_nsdl(period_from, period_to, name):
    return f"""NSDL
National Securities Depository Limited
CONSOLIDATED ACCOUNT STATEMENT (CAS)
Statement for the period from {dfmt(period_from, 'd-M-Y')} to {dfmt(period_to, 'd-M-Y')}

{name.upper()}
FLAT 3B, PALM GROVE APARTMENTS, KOCHI 682020
PAN: XXXXX{digits(4)}X
CAS ID: NS{nz_digits(8)}
"""


def cas_header_cdsl(period_from, period_to, name):
    return f"""Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT
STATEMENT FOR THE PERIOD FROM {dfmt(period_from, 'd-m-Y')} TO {dfmt(period_to, 'd-m-Y')}

CAS ID : CD{nz_digits(9)}
{name.upper()}
PAN : XXXXX{digits(4)}X
"""


def cas_01():
    """NSDL, asset class sections, NCDs with full dates, G-sec with a year, SDL, SGB, MF folios."""
    st = date(2026, 11, 30)
    hold, eq_rows, bond_rows, gov_rows, sgb_rows, mf_rows = [], [], [], [], [], []
    for nm in ["KESTREL CABLES LIMITED", "NILGIRI SPECIALITY FOODS LIMITED", "ARAVALLI HOUSING FINANCE LIMITED"]:
        u = r.randint(10, 400)
        pr = r.randint(9000, 350000)
        eq_rows.append(f"{eq_isin()}  {nm:<42}{u:>8}{'0':>8}{price2(pr):>14}{money2(val(u, pr)):>16}")
    # NCDs
    for issuer, cpn, d in [("SAHYADRI FINCORP LIMITED", 935, date(2029, 3, 18)),
                           ("COROMANDEL HOME LOANS LIMITED", 880, date(2031, 7, 9))]:
        i = ncd_isin()
        u = r.choice([50, 75, 120, 200])
        pr = r.randint(99000, 104500)
        v = val(u, pr)
        nm = f"{cpn // 100}.{cpn % 100:02d}% {issuer} SEC NCD {dfmt(d, 'd-MU-Y')}"
        bond_rows.append(f"{i}  {nm:<64}{'1,000.00':>10}{u:>8}{price2(pr):>12}{money2(v):>16}")
        hold.append({"isin": i, "security": "corporateBond", "units": u, "value_minor": v, "coupon_bps": cpn,
                     "face_value_minor": 100000, "matures_on": iso(d)})
    # G-sec with year only, SDL with a full date
    i = gsec_isin(2037)
    u, pr = 400, r.randint(10010, 10480)
    v = val(u, pr)
    gov_rows.append(f"{i}  {'7.18% GOVT. STOCK 2037':<64}{'100.00':>10}{u:>8}{price2(pr):>12}{money2(v):>16}")
    hold.append({"isin": i, "security": "government", "units": u, "value_minor": v, "coupon_bps": 718,
                 "face_value_minor": 10000, "maturity_year": 2037})
    i = sdl_isin("15", 2025)
    u, pr = 250, r.randint(9950, 10300)
    v = val(u, pr)
    d = date(2035, 2, 8)
    gov_rows.append(f"{i}  {'7.42% KARNATAKA SDL 2035 (MAT ' + dfmt(d, 'd-MU-Y') + ')':<64}{'100.00':>10}{u:>8}{price2(pr):>12}{money2(v):>16}")
    hold.append({"isin": i, "security": "government", "units": u, "value_minor": v, "coupon_bps": 742,
                 "face_value_minor": 10000, "matures_on": iso(d)})
    # SGB
    i = gsec_isin(2021)
    u, pr = 12, r.randint(1150000, 1320000)
    v = val(u, pr)
    sgb_rows.append(f"{i}  {'SGB 2.50% 2021-22 SERIES IX':<64}{u:>8}{price2(pr):>14}{money2(v):>16}")
    hold.append({"isin": i, "security": "goldBond", "units": u, "value_minor": v, "coupon_bps": 250})
    for sch in ["ICICI Prudential Gilt Fund - Direct Plan - Growth", "Axis Banking & PSU Debt Fund - Direct Growth"]:
        u = round(r.uniform(200, 3000), 3)
        nav = r.randint(2500, 9000)
        mf_rows.append(f"{nz_digits(8)}/{digits(2)}  {sch:<58}{u:>12.3f}{price2(nav):>10}{money2(val(u, nav)):>16}")
    name = in_name()
    text = cas_header_nsdl(date(2026, 11, 1), st, name) + f"""
NSDL Demat Account
DP Name : KESARI SECURITIES PVT LTD     DP ID : IN30{nz_digits(4)}     Client ID : {nz_digits(8)}

Equities (E)
ISIN          Security                                  Current Bal  Pledged   Market Price (`)   Value (`)
{chr(10).join(eq_rows)}

Corporate Bonds (B)
ISIN          Security                                                        Face Value  Current Bal  Market Price  Value (`)
{chr(10).join(bond_rows)}

Government Securities (G)
ISIN          Security                                                        Face Value  Current Bal  Market Price  Value (`)
{chr(10).join(gov_rows)}

Sovereign Gold Bonds
ISIN          Security                                                        Units    Market Price   Value (`)
{chr(10).join(sgb_rows)}

Mutual Fund Folios (F)
Folio No.     Scheme Name                                                  Units      NAV        Value (`)
{chr(10).join(mf_rows)}

Note: Values are based on the closing prices of {dfmt(st, 'd-M-Y')}. Bonds are valued at the last traded price or, where not traded, at the face value.
"""
    return text, {"id": "cas10_01_nsdl_sections", "depository": "nsdl", "statement_date": iso(st), "equities": 3,
                  "funds": 2, "tags": ["nsdl", "section_tables", "sdl_full_date", "gsec_year_only", "sgb_series",
                                       "gilt_and_psu_debt_funds_skipped", "backtick_rupee"]}, hold


def cas_02():
    """CDSL fixed columns with free/pledge/lock-in balances; coded NCD names, T-bill, SGB with a date, gold ETF."""
    st = date(2026, 11, 30)
    rows, hold, tot = [], [], []

    def row(i, nm, cur, free, pledge, lock, rate):
        v = val(cur, rate)
        tot.append(v)
        rows.append(f"{i}  {nm:<40}{cur:>11.3f}{free:>11.3f}{pledge:>11.3f}{lock:>11.3f}{price2(rate):>12}{money2(v):>15}")
        return v

    for nm in ["PRAYAG MOTORS LTD - EQ", "VEDIKA RETAIL LIMITED - EQ"]:
        u = r.randint(20, 300)
        row(eq_isin(), nm, u, u, 0, 0, r.randint(15000, 260000))
    row(mf_isin(), "NIPPON INDIA ETF GOLD BEES", 400, 400, 0, 0, r.randint(6500, 7800))
    # coded NCDs
    for cpn, short, d, fv, fvtxt in [(910, "TAPTI FIN", date(2030, 6, 15), 100000, "FVRS1000"),
                                     (1025, "KAVERI MICROCRED", date(2028, 10, 4), 100000, "FVRS1000"),
                                     (790, "NARMADA HFC", date(2033, 3, 11), 10000000, "FVRS1LAC")]:
        i = ncd_isin(sub=(fv > 100000))
        u = r.choice([1, 2, 5]) if fv > 100000 else r.choice([60, 100, 150, 250])
        pledged = u // 5 if fv == 100000 else 0
        pr = r.randint(int(fv * 0.98), int(fv * 1.03))
        c = f"{cpn / 100:.2f}"
        nm = f"{c} {short} NCD {d.day:02d}{CDSL_MON[d.month - 1]}{d.year % 100:02d} {fvtxt}"
        v = row(i, nm, u, u - pledged, pledged, 0, pr)
        hold.append({"isin": i, "security": "corporateBond", "units": u, "value_minor": v, "coupon_bps": cpn,
                     "face_value_minor": fv, "matures_on": iso(d)})
    # T-bill
    d = date(2027, 6, 3)
    i = tbill_isin(2027)
    u, pr = 1000, r.randint(9650, 9790)
    v = row(i, f"GOI TBILL 182D {d.day:02d}{CDSL_MON[d.month - 1]}{d.year % 100:02d}", u, u, 0, 0, pr)
    hold.append({"isin": i, "security": "government", "units": u, "value_minor": v, "matures_on": iso(d)})
    # SGB with a maturity date in the name
    d = date(2031, 8, 17)
    i = gsec_isin(2023)
    u, pr = 20, r.randint(1150000, 1320000)
    v = row(i, f"SGB 2.50% {d.day:02d}{CDSL_MON[d.month - 1]}{d.year % 100:02d} SR II 23-24", u, u, 0, 0, pr)
    hold.append({"isin": i, "security": "goldBond", "units": u, "value_minor": v, "coupon_bps": 250,
                 "matures_on": iso(d)})
    r.shuffle(rows)
    name = in_name()
    text = cas_header_cdsl(date(2026, 11, 1), st, name) + f"""
HOLDING STATEMENT AS ON {dfmt(st, 'd-m-Y')}
BO ID : 1208{nz_digits(12)}     DP NAME : ZENITH STOCK BROKING LTD

ISIN          SECURITY                                CURRENT BAL   FREE BAL  PLEDGE BAL LOCK IN BAL       RATE          VALUE
{chr(10).join(rows)}
                                                                                          PORTFOLIO VALUE {money2(sum(tot))}

NOTE: PLEDGE BAL includes securities pledged as margin with the clearing member.
"""
    return text, {"id": "cas10_02_cdsl_coded", "depository": "cdsl", "statement_date": iso(st), "equities": 2,
                  "funds": 1, "tags": ["cdsl", "coded_names", "pledged_balance", "tbill", "sgb_with_date",
                                       "fvrs1lac", "shuffled_rows", "gold_etf_skipped"]}, hold


def cas_03():
    """CDSL equity only, with a Bharat Bond ETF, a liquid ETF and debt mutual funds; no debt holdings."""
    st = date(2026, 10, 31)
    rows = []
    for nm in ["SIVAKASI MATCH WORKS LTD", "HIMGIRI CEMENT LTD", "DECCAN PAINTS LTD", "OMKAR PHARMA LTD"]:
        u = r.randint(5, 500)
        pr = r.randint(5000, 400000)
        rows.append(f"{eq_isin()} | {nm} - EQ | {u}.000 | {u}.000 | 0.000 | {price2(pr)} | {money2(val(u, pr))}")
    for nm in ["EDELWEISS MF BHARAT BOND ETF APR 2032", "DSP NIFTY 1D RATE LIQUID ETF"]:
        u = r.randint(10, 300)
        pr = r.randint(100000, 140000)
        rows.append(f"{mf_isin()} | {nm} | {u}.000 | {u}.000 | 0.000 | {price2(pr)} | {money2(val(u, pr))}")
    mf = []
    for sch in ["HDFC Corporate Bond Fund - Direct Growth", "SBI Magnum Gilt Fund - Direct Growth",
                "Kotak Bond Short Term Fund - Direct Growth"]:
        u = round(r.uniform(300, 4000), 3)
        nav = r.randint(3000, 9000)
        mf.append(f"{sch} | Folio {nz_digits(9)} | Units {u:.3f} | NAV {price2(nav)} | Value {money2(val(u, nav))}")
    text = cas_header_cdsl(date(2026, 10, 1), st, in_name()) + f"""
HOLDING STATEMENT AS ON {dfmt(st, 'd-MU-Y')}
BO ID : 1301{nz_digits(12)}  DP : SURYA FINSTOCK LIMITED

ISIN | SECURITY | CURRENT BAL | FREE BAL | PLEDGE BAL | MARKET PRICE | VALUE
{chr(10).join(rows)}

MUTUAL FUND UNITS HELD IN STATEMENT OF ACCOUNT (SOA) FORM
{chr(10).join(mf)}

No transactions during the period.
"""
    return text, {"id": "cas10_03_cdsl_equity_only", "depository": "cdsl", "statement_date": iso(st),
                  "equities": 4, "funds": 5, "tags": ["cdsl", "equity_only", "pipe_columns", "bharat_bond_etf",
                                                      "liquid_etf", "debt_funds_skipped"]}, []


def cas_04():
    """NSDL with equities whose names sound like debt (and one with a year), next to one NCD and one SDL."""
    st = date(2026, 11, 30)
    eq = []
    names = ["SOVEREIGN AGRO MILLS LIMITED", "SECURED LOGISTICS LIMITED", "COUPON CRAFT RETAIL LIMITED",
             "GILT EDGE TEXTILES LIMITED", "TREASURY TECH SOLUTIONS LIMITED", "PERPETUAL BONDING ADHESIVES LIMITED",
             "VISION 2030 INFRA LIMITED"]
    for nm in names:
        u = r.randint(10, 600)
        pr = r.randint(3000, 90000)
        eq.append(f"{eq_isin()} {nm} | {u} | {price2(pr)} | {money2(val(u, pr))}")
    etf = []
    for nm in ["SBI ETF 10 YEAR GILT", "NIPPON INDIA ETF LONG TERM GILT"]:
        u = r.randint(50, 900)
        pr = r.randint(2400, 3100)
        etf.append(f"{mf_isin()} {nm} | {u} | {price2(pr)} | {money2(val(u, pr))}")
    hold = []
    i = ncd_isin()
    u, pr = 80, r.randint(99500, 102500)
    d = date(2029, 12, 22)
    v = val(u, pr)
    bonds = [f"{i} 9.40% GODAVARI GOLD LOANS LIMITED SR I NCD {dfmt(d, 'd-M-Y')} FV 1000 | {u} | {price2(pr)} | {money2(v)}"]
    hold.append({"isin": i, "security": "corporateBond", "units": u, "value_minor": v, "coupon_bps": 940,
                 "face_value_minor": 100000, "matures_on": iso(d)})
    i = sdl_isin("27", 2024)
    u, pr = 300, r.randint(9900, 10250)
    v = val(u, pr)
    bonds.append(f"{i} 7.24% TAMIL NADU SDL 2036 FV 100 | {u} | {price2(pr)} | {money2(v)}")
    hold.append({"isin": i, "security": "government", "units": u, "value_minor": v, "coupon_bps": 724,
                 "face_value_minor": 10000, "maturity_year": 2036})
    text = cas_header_nsdl(date(2026, 11, 1), st, in_name()) + f"""
Your demat account(s) with NSDL
DP: PRAGATI CAPITAL SERVICES LTD   DP ID IN30{nz_digits(4)}   Client ID {nz_digits(8)}

Equity Shares
ISIN Security | No. of Shares | Market Price (Rs.) | Value (Rs.)
{chr(10).join(eq)}

Exchange Traded Funds
ISIN Security | Units | NAV/Market Price (Rs.) | Value (Rs.)
{chr(10).join(etf)}

Debt Securities
ISIN Security | Quantity | Market Price (Rs.) | Value (Rs.)
{chr(10).join(bonds)}
"""
    return text, {"id": "cas10_04_nsdl_debt_named_equities", "depository": "nsdl", "statement_date": iso(st),
                  "equities": 7, "funds": 2, "tags": ["nsdl", "debt_sounding_equity_names", "year_in_equity_name",
                                                      "gilt_etfs", "sdl_year_only"]}, hold


def cas_05():
    """NSDL CAS over two demat accounts (NSDL and CDSL), page breaks with repeated headers inside the bond table,
    a floating rate GOI bond with no coupon printed, and a bond whose name wraps."""
    st = date(2026, 11, 30)
    hold = []

    def bond(i, nm, fv, u, pr, sec, **lab):
        v = val(u, pr)
        hold.append(dict({"isin": i, "security": sec, "units": u, "value_minor": v}, **lab))
        return f"{i}  {nm:<56}{price2(fv):>10}{u:>7}{price2(pr):>12}{money2(v):>15}", v

    a_rows = []
    d1 = date(2028, 4, 26)
    r1, _ = bond(ncd_isin(), f"8.65% ORISSA RURAL CREDIT LTD NCD {dfmt(d1, 'd-MU-Y')}", 100000, 140,
                 r.randint(99000, 101500), "corporateBond", coupon_bps=865, face_value_minor=100000,
                 matures_on=iso(d1))
    a_rows.append(r1)
    i2 = gsec_isin(2034)
    r2, _ = bond(i2, "GOI FLOATING RATE BOND 2034", 10000, 500, r.randint(9950, 10200), "government",
                 face_value_minor=10000, maturity_year=2034)
    a_rows.append(r2)
    b_rows = []
    d3 = date(2032, 1, 30)
    i3 = ncd_isin(sub=True)
    v3 = val(2, 10125000)
    hold.append({"isin": i3, "security": "corporateBond", "units": 2, "value_minor": v3, "coupon_bps": 815,
                 "face_value_minor": 10000000, "matures_on": iso(d3)})
    b_rows.append(f"{i3}  {'8.15% KONKAN CO-OPERATIVE FINANCE CORPORATION LIMITED':<56}{price2(10000000):>10}{2:>7}{price2(10125000):>12}{money2(v3):>15}")
    b_rows.append(f"{'':14}{'UNSECURED SUBORDINATED TIER II BONDS SERIES 3':<56}")
    b_rows.append(f"{'':14}{'MATURITY ' + dfmt(d3, 'd-MU-Y'):<56}")
    d4 = date(2033, 6, 14)
    r4, _ = bond(sdl_isin("19", 2023), f"7.55% MAHARASHTRA SDL {dfmt(d4, 'd-MU-Y')}", 10000, 600,
                 r.randint(10020, 10350), "government", coupon_bps=755, face_value_minor=10000, matures_on=iso(d4))
    b_rows.append(r4)
    eq_a = []
    for nm in ["MALABAR SPICES LIMITED", "BHAVANI TEXTILE MILLS LIMITED"]:
        u = r.randint(10, 200)
        pr = r.randint(20000, 120000)
        eq_a.append(f"{eq_isin()}  {nm:<56}{u:>7}{price2(pr):>12}{money2(val(u, pr)):>15}")
    hdr = f"ISIN          {'Security':<56}{'Face Val':>10}{'Qty':>7}{'Mkt Price':>12}{'Value (Rs.)':>15}"
    text = cas_header_nsdl(date(2026, 11, 1), st, in_name()) + f"""
ACCOUNT 1 OF 2
NSDL Demat Account   DP ID: IN30{nz_digits(4)}   Client ID: {nz_digits(8)}   DP: COCHIN STOCK HOLDINGS LTD

Equity Shares
ISIN          {'Security':<56}{'Qty':>7}{'Mkt Price':>12}{'Value (Rs.)':>15}
{chr(10).join(eq_a)}

Bonds and Government Securities
{hdr}
{a_rows[0]}
------------------------------------------------------------------------------------------------------
NSDL CAS  |  {dfmt(st, 'd-M-Y')}                                                          Page 2 of 4
------------------------------------------------------------------------------------------------------
Bonds and Government Securities (continued)
{hdr}
{a_rows[1]}

ACCOUNT 2 OF 2
CDSL Demat Account   BO ID: 1204{nz_digits(12)}   DP: ANANTHA SHARES AND STOCKS LTD

Bonds and Government Securities
{hdr}
{chr(10).join(b_rows)}

------------------------------------------------------------------------------------------------------
NSDL CAS  |  {dfmt(st, 'd-M-Y')}                                                          Page 3 of 4
------------------------------------------------------------------------------------------------------
"""
    return text, {"id": "cas10_05_nsdl_two_accounts_pages", "depository": "nsdl", "statement_date": iso(st),
                  "equities": 2, "funds": 0, "tags": ["nsdl", "two_demat_accounts", "page_breaks",
                                                      "repeated_headers", "frb_no_coupon", "wrapped_name",
                                                      "tier2_bond"]}, hold


def cas_06():
    """CDSL with an asset class summary first, a tax free PSU bond, an AT1 perpetual with a call date, and a
    transactions section that buys a bond during the period."""
    st = date(2026, 10, 31)
    hold, rows = [], []

    def add(i, nm, u, pr, sec, **lab):
        v = val(u, pr)
        hold.append(dict({"isin": i, "security": sec, "units": u, "value_minor": v}, **lab))
        rows.append(f"{i} {nm:<46} {u:>10.3f} {price2(pr):>12} {money2(v):>15}")
        return v

    eq_vals = []
    for nm in ["KALINGA STEEL TUBES LTD", "SARAYU HOSPITALS LTD", "NEELKANTH CHEMICALS LTD"]:
        u = r.randint(10, 300)
        pr = r.randint(10000, 200000)
        eq_vals.append(val(u, pr))
        rows.append(f"{eq_isin()} {nm + ' - EQ':<46} {u:>10.3f} {price2(pr):>12} {money2(val(u, pr)):>15}")
    d = date(2031, 1, 11)
    bond_v = add(isin(f"INE906B07{r.choice('ABCDEFGH')}{r.randint(0, 9)}"),
                 f"7.35 NHAI TAX FREE BD {d.day:02d}{CDSL_MON[d.month - 1]}{d.year % 100:02d} FVRS1000", 300,
                 r.randint(104000, 108000), "corporateBond", coupon_bps=735, face_value_minor=100000, matures_on=iso(d))
    bond_v += add(ncd_isin(sub=True), "8.55 MALWA BANK PERP AT1 BD CALL 2029 FVRS1CR", 1, r.randint(1000000000, 1015000000),
                  "corporateBond", coupon_bps=855, face_value_minor=1000000000, perpetual=True)
    d2 = date(2028, 2, 21)
    bond_v += add(ncd_isin(), f"9.80 SATPURA FINLEASE NCD {d2.day:02d}{CDSL_MON[d2.month - 1]}{d2.year % 100:02d} FVRS1000",
                  45, r.randint(99000, 101000), "corporateBond", coupon_bps=980, face_value_minor=100000,
                  matures_on=iso(d2))
    bought = hold[-1]
    summary = f"""SUMMARY OF YOUR PORTFOLIO AS ON {dfmt(st, 'd-m-Y')}
ASSET CLASS                     VALUE (RS.)
EQUITY SHARES                   {money2(sum(eq_vals)):>15}
CORPORATE BONDS / DEBENTURES    {money2(bond_v):>15}
MUTUAL FUNDS                    {money2(0):>15}
TOTAL                           {money2(sum(eq_vals) + bond_v):>15}
"""
    text = cas_header_cdsl(date(2026, 10, 1), st, in_name()) + f"""
{summary}
HOLDING STATEMENT AS ON {dfmt(st, 'd-m-Y')}
BO ID : 1203{nz_digits(12)}   DP : NIRMAL BANG SECURITIES PRIVATE LIMITED

ISIN         SECURITY                                       CURRENT BAL         RATE           VALUE
{chr(10).join(rows)}

TRANSACTIONS FOR THE PERIOD {dfmt(date(2026, 10, 1), 'd-m-Y')} TO {dfmt(st, 'd-m-Y')}
DATE        ISIN          DESCRIPTION                              OPENING   CREDIT   DEBIT   CLOSING
14-10-2026  {bought['isin']}  BY MARKET PURCHASE (ON-MARKET)              0.000   {bought['units']:.3f}   0.000   {bought['units']:.3f}
"""
    return text, {"id": "cas10_06_cdsl_summary_perp_txn", "depository": "cdsl", "statement_date": iso(st),
                  "equities": 3, "funds": 0, "tags": ["cdsl", "summary_table_first", "tax_free_psu_bond",
                                                      "perpetual_at1_call_year", "fvrs1cr", "transactions_after"]}, hold


# =================================================================
# Assembly
# =================================================================
def run(fn, *args, source=None):
    c = fn(*args)
    if source:
        c["source"] = source
    elif c["source"] is None:
        c["source"] = c["expect"]["kind"]
    key = "_".join(str(a) if isinstance(a, (str, int, bool)) else (a[0].split()[0].lower() if isinstance(a, tuple) else "")
                   for a in args)
    c["template"] = fn.__name__ + (f"_{key}" if key else "")
    return c


def build_insurance():
    M = UAE_MOTOR_INS
    out = []
    # renewal due
    out += [run(ren_lic_sms, False), run(ren_lic_sms, False), run(ren_lic_sms, True)]
    out += [run(ren_star_health) for _ in range(2)]
    out += [run(ren_uae_motor, M[i]) for i in (0, 1, 2, 9)]
    out += [run(ren_icici_lombard_car) for _ in range(2)]
    out += [run(ren_hdfc_life_grace) for _ in range(2)]
    out += [run(ren_kotak_lapse_revival) for _ in range(2)]
    out += [run(ren_broker_dekho) for _ in range(2)]
    out += [run(ren_uae_individual_health, w) for w in [
        ("National General Insurance Co. (PJSC)", ["national general insurance", "ngi"], "health@ngi-mail.ae"),
        ("Qatar Insurance Company", ["qatar insurance", "qic"], "uae.health@qic-mail.ae")]]
    out += [run(ren_uae_home), run(ren_tata_aig_travel)]
    out += [run(ren_niva_autorenew) for _ in range(2)]
    out += [run(ren_sbi_life_short) for _ in range(2)]
    out += [run(ren_uae_motor_sms), run(ren_zurich_usd)]
    # policy issued
    out += [run(iss_uae_motor, M[i]) for i in (3, 4, 5)]
    out += [run(iss_uae_motor_arabic)]
    out += [run(iss_uae_group_health, w) for w in [
        ("National Health Insurance Company - Daman PJSC", ["daman", "national health insurance"], "Daman",
         "Falcon Freight LLC"),
        ("Sukoon Insurance PJSC", ["sukoon"], "NextCare", "Harbor Point Hospitality LLC")]]
    out += [run(iss_india_group_health)]
    out += [run(iss_tata_aia_term) for _ in range(2)]
    out += [run(iss_edelweiss_savings), run(iss_digit_health)]
    out += [run(iss_acko_car) for _ in range(2)]
    out += [run(iss_uae_travel, w) for w in [
        ("Dubai National Insurance & Reinsurance PSC", ["dubai national insurance", "dni"], "travel@dni-mail.ae"),
        ("Arabia Insurance Company", ["arabia insurance"], "travel@arabiainsurance-mail.ae")]]
    out += [run(iss_india_home)]
    out += [run(iss_royal_sundaram_renewed) for _ in range(2)]
    out += [run(iss_lic_bond)]
    # premium paid
    out += [run(paid_lic_receipt) for _ in range(2)]
    out += [run(paid_sms, w) for w in [
        ("Tata AIG General Insurance Company Limited", ["tata aig"], "Tata AIG", "alerts@tataaig-mail.in"),
        ("Care Health Insurance Limited", ["care health"], "Care Health", "alerts@carehealth-mail.in"),
        ("SBI General Insurance Company Limited", ["sbi general"], "SBI General", "alerts@sbigeneral-mail.in")]]
    out += [run(paid_uae_motor) for _ in range(2)]
    out += [run(paid_autodebit, w) for w in [
        ("Niva Bupa Health Insurance Company Limited", ["niva bupa"], "care@nivabupa-mail.in"),
        ("Aditya Birla Health Insurance Co. Limited", ["aditya birla health", "aditya birla"],
         "care@adityabirlahealth-mail.in")]]
    out += [run(paid_gateway), run(paid_bank_billpay)]
    out += [run(paid_monthly_term) for _ in range(2)]
    out += [run(paid_uae_health_instalment), run(paid_hdfc_life_savings)]
    out += [run(paid_star_will_send) for _ in range(2)]
    out += [run(paid_takaful_contribution) for _ in range(2)]
    out += [run(paid_lic_sms_bilingual)]
    # claim update
    out += [run(clm_auto_ack, w) for w in [
        ("Bajaj General Insurance Limited", ["bajaj general", "bajaj allianz general", "bajaj allianz"],
         "claims.ack@bajajgeneral-mail.in", "IN", "motor", "motor"),
        ("Go Digit General Insurance Ltd.", ["digit", "go digit"], "claims@godigit-mail.in", "IN", "health", "health"),
        ("Union Insurance Company PJSC", ["union insurance"], "claims@unionins-mail.ae", "AE", "motor", "motor")]]
    out += [run(clm_tpa_query, w) for w in [
        ("Aditya Birla Health Insurance Co. Limited", ["aditya birla health", "aditya birla"],
         "Medi Assist Insurance TPA Pvt. Ltd.", ""),
        ("The New India Assurance Co. Ltd.", ["new india"], "Family Health Plan Insurance TPA Ltd.", "")]]
    out += [run(clm_cashless_approved, w) for w in [
        ("United India Insurance Company Limited", ["united india"], "Paramount Health Services & Insurance TPA"),
        ("National Insurance Company Limited", ["national insurance"], "Raksha Health Insurance TPA")]]
    out += [run(clm_reimb_paid, w) for w in [
        ("Care Health Insurance Limited", ["care health"], "claims@carehealth-mail.in"),
        ("Star Health and Allied Insurance Co. Ltd.", ["star health"], "claims@starhealth-notify.in")]]
    out += [run(clm_rejected, w) for w in [
        ("Niva Bupa Health Insurance Company Limited", ["niva bupa"], "claims@nivabupa-mail.in"),
        ("Manipal Cigna Health Insurance Company Limited", ["manipal cigna", "manipalcigna"], "claims@manipalcigna-mail.in")]]
    out += [run(clm_uae_motor_approved, M[i]) for i in (7, 8)]
    out += [run(clm_uae_health_paid, w) for w in [
        ("Orient Insurance PJSC", ["orient insurance", "orient"], "NextCare"),
        ("Al Buhaira National Insurance Company", ["al buhaira"], "NAS")]]
    out += [run(clm_travel_info)]
    out += [run(clm_sms_approved, w) for w in [
        ("ICICI Lombard General Insurance Company Limited", ["icici lombard"], "ICICI Lombard", "alerts@icicilombard-mail.in"),
        ("HDFC ERGO General Insurance Company Limited", ["hdfc ergo"], "HDFC ERGO", "alerts@hdfcergo-mail.in")]]
    out += [run(clm_uae_rejected), run(clm_partial), run(clm_portal_submitted)]
    # policy ended
    out += [run(end_surrender, w) for w in [
        ("SBI Life Insurance Co. Ltd.", ["sbi life"], "servicing@sbilife-mail.in"),
        ("HDFC Life Insurance Company Limited", ["hdfc life"], "servicing@hdfclife-notify.in")]]
    out += [run(end_surrender_usd), run(end_surrender_sms)]
    out += [run(end_lic_maturity) for _ in range(2)]
    out += [run(end_private_maturity)]
    out += [run(end_uae_motor_cancel, M[i]) for i in (0, 9)]
    out += [run(end_freelook), run(end_term_lapsed), run(end_health_lapsed), run(end_ported_cancel)]
    # negatives
    out += [run(n_ooo_staff, v) for v in range(3)] + [run(n_ooo_broker, 0)]
    out += [run(n_auto_reply_ticket, v) for v in range(2)]
    out += [run(n_otp, v) for v in range(4)]
    out += [run(n_bank_otp, v) for v in range(2)]
    out += [run(n_subscription_premium, v) for v in range(3)]
    out += [run(n_expense_claim, v) for v in range(2)]
    for fn in (n_topup_ad, n_term_offer, n_travel_quote, n_motor_quote, n_warranty, n_newsletter, n_loan_emi,
               n_card_statement, n_switch_offer):
        out += [run(fn, v) for v in range(2)]
    for fn in (n_privacy_policy, n_card_benefit, n_cashback_claim, n_flight_refund, n_hospital_appt, n_wellness,
               n_regulator, n_mf_statement, n_ulip_statement, n_gym_renewal, n_domain_renewal, n_rta_renewal,
               n_payslip_gmc, n_tax_proof, n_agent_greeting, n_webinar, n_job_alert, n_claim_survey, n_quote_ready,
               n_pet_offer, n_kyc_nominee, n_policy_loan, n_bonus_declaration, n_abandoned, n_open_enrolment,
               n_rental_cdw, n_courier_insurance, n_bank_crosssell, n_service_car, n_proposal_pending, n_dicgc_like,
               n_network_change, n_new_device, n_bank_statement, n_insurer_dividend):
        out += [run(fn, 0)]
    return out


def build_deposit():
    out = []
    out += [run(op_psu_sms, k) for k in PSU_SMS_OPEN]
    out += [run(op_psu_bilingual, k) for k in ("pnb", "bob", "union")]
    out += [run(op_private_email, k) for k in ("hdfc", "icici", "axis", "kotak", "idfc")]
    out += [run(op_sfb_app, k) for k in ("au", "suryoday")]
    out += [run(op_nbfc, k) for k in ("bajaj", "shriram", "pnbhfl")]
    out += [run(op_uae_conv, k) for k in ("enbd", "adcb", "mashreq", "cbd", "nbf")]
    out += [run(op_uae_islamic, k) for k in ("adib", "ei", "sib_ae")]
    out += [run(op_nre), run(op_fcnr), run(op_uae_usd), run(op_bob_uae), run(op_coop), run(op_dcb_insured)]
    out += [run(rn_psu_sms, k) for k in ("sbi", "uco")]
    out += [run(rn_psu_bilingual, k) for k in ("bob", "canara")]
    out += [run(rn_hdfc_two_numbers)]
    out += [run(rn_auto_renew_notice_in, k, source="renewal_notice") for k in ("icici", "axis")]
    out += [run(rn_auto_renew_notice_ae, k, source="renewal_notice") for k in ("enbd", "adcb", "fab")]
    out += [run(rn_uae_rollover, k) for k in ("mashreq", "rak")]
    out += [run(rn_islamic, k) for k in ("adib", "dib")]
    out += [run(rn_nbfc)]
    out += [run(rn_private_short, k) for k in ("federal", "equitas")]
    out += [run(rn_union_email)]
    out += [run(mt_psu_sms, k) for k in ("sbi", "pnb", "mahabank")]
    out += [run(mt_psu_bilingual, k) for k in ("canara", "iob")]
    out += [run(mt_uae, k) for k in ("enbd", "rak", "cbd")]
    out += [run(mt_islamic, k) for k in ("adib", "ei")]
    out += [run(mt_nbfc, k) for k in ("shriram", "mmfsl")]
    out += [run(mt_fcnr)]
    out += [run(mt_with_tds, k) for k in ("axis", "kotak")]
    out += [run(mt_overdue)]
    out += [run(mt_private_email, k) for k in ("idfc", "hdfc")]
    out += [run(mt_sfb), run(mt_coop)]
    out += [run(cl_netbanking, k) for k in ("icici", "hdfc", "axis")]
    out += [run(cl_psu_sms, k) for k in ("sbi", "indian")]
    out += [run(cl_uae_break, k) for k in ("adcb", "fab", "mashreq")]
    out += [run(cl_nbfc), run(cl_islamic), run(cl_bilingual), run(cl_sfb)]
    # negatives
    out += [run(f_rate_card, v) for v in range(3)]
    out += [run(f_otp, v) for v in range(3)]
    out += [run(f_loan_card, v) for v in range(3)]
    for fn in (f_interest_cert, f_15g, f_ppf, f_rd, f_nsc_kvp, f_scss_ssy, f_sb_interest, f_fd_interest_payout,
               f_security_deposit, f_cash_cheque, f_corp_fd_ad, f_nomination_kyc, f_booking_pending, f_tbill_debt):
        out += [run(fn, v) for v in range(2)]
    for fn in (f_tds_cert, f_loan_against_fd, f_salary, f_broker_funds, f_hotel_deposit, f_fd_marketing_ae,
               f_calculator, f_statement_summary, f_dicgc, f_gold_deposit, f_crypto_deposit, f_bank_otp_login,
               f_mf_maturity, f_sukuk, f_ncd, f_sweep_promo):
        out += [run(fn, 0)]
    return out


META = {
    "generator": GEN,
    "seed": SEED,
    "note": ("Tenth fresh held-out batch. Frozen before the first run. Do not tune the readers against it. "
             "All people, numbers and holdings are made up. Labels describe only what each mail's own words say."),
}

ORDER = ["id", "source", "country", "from", "subject", "body", "received_at", "tags", "expect", "template"]


def finish(cases, prefix):
    r.shuffle(cases)
    out = []
    for n, c in enumerate(cases, 1):
        c["id"] = f"{prefix}-{n:03d}"
        fix = LABEL_FIXES.get(c["id"])
        if fix and c["expect"] is not None:
            for k, v in fix.items():
                if v is None:
                    c["expect"].pop(k, None)
                else:
                    c["expect"][k] = v
        out.append({k: c[k] for k in ORDER})
    return out


def main():
    ins = finish(build_insurance(), "ins10")
    dep = finish(build_deposit(), "dep10")
    cas = [cas_01(), cas_02(), cas_03(), cas_04(), cas_05(), cas_06()]
    os.makedirs(os.path.join(OUT, "cas"), exist_ok=True)
    with open(os.path.join(OUT, "insurance.json"), "w", encoding="utf-8") as f:
        json.dump({"meta": META, "cases": ins}, f, ensure_ascii=False, indent=1)
        f.write("\n")
    with open(os.path.join(OUT, "deposit.json"), "w", encoding="utf-8") as f:
        json.dump({"meta": META, "cases": dep}, f, ensure_ascii=False, indent=1)
        f.write("\n")
    samples = []
    for text, lab, hold in cas:
        fn = f"cas/{lab['id']}.txt"
        with open(os.path.join(OUT, fn), "w", encoding="utf-8") as f:
            f.write(text)
        samples.append(dict(lab, file=fn, holdings=hold))
    with open(os.path.join(OUT, "cas_labels.json"), "w", encoding="utf-8") as f:
        json.dump({"meta": META, "samples": samples}, f, ensure_ascii=False, indent=1)
        f.write("\n")
    pos_i = sum(1 for c in ins if c["expect"])
    pos_d = sum(1 for c in dep if c["expect"])
    print(f"insurance: {pos_i} positives, {len(ins) - pos_i} negatives")
    print(f"deposit: {pos_d} positives, {len(dep) - pos_d} negatives")
    print(f"cas: {len(samples)} statements, {sum(len(s['holdings']) for s in samples)} debt holdings")


if __name__ == "__main__":
    main()
