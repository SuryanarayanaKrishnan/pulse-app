#!/usr/bin/env python3
"""Self-check for test/fixtures/fresh_heldout_14: every label against its own text.

For each labelled field the generator recorded the exact text it printed
(evidence.json). This script checks, without any reader code, that
  * the evidence occurs in the mail (subject + body, HTML unescaped and
    stripped too) as a whole word (no letter or digit glued on either side);
  * the evidence really means the labelled value (amounts parse to the
    labelled minor units, dates render from the labelled ISO date, rates
    parse to the labelled basis points, last four digits end the printed
    number, the currency marker matches the currency);
  * one insurer / bank alias occurs as a whole word in sender, subject or body;
  * claim status and end reason words are present in the mail.
CAS: ISIN check digits, every printed fact present and meaning its label.
Exits 1 on any error.
"""
import datetime as dt
import html
import importlib.util
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_14')
spec = importlib.util.spec_from_file_location('gen14', os.path.join(ROOT, 'tool', 'gen_fresh_heldout_14.py'))
G = importlib.util.module_from_spec(spec)
spec.loader.exec_module(G)

errors, warnings = [], []


def texts(*parts):
    raw = '\n'.join(p for p in parts if p)
    un = html.unescape(raw)
    stripped = re.sub(r'<[^>]+>', ' ', un)
    return [raw, un, stripped]


def whole(ev, variants):
    pat = re.compile(r'(?<![A-Za-z0-9])' + re.escape(ev) + r'(?![A-Za-z0-9])')
    return any(pat.search(t) for t in variants)


def whole_ci(word, variants):
    pat = re.compile(r'(?<![a-z0-9])' + re.escape(word.lower()) + r'(?![a-z0-9])')
    return any(pat.search(t.lower()) for t in variants)


STYLES = G.DATE_STYLES + ['d Mon']
MON3 = G.MON


def date_forms(d):
    out = {G.fdate(d, s) for s in STYLES}
    out.add(f'{d.day:02d}{G.NSDL_MON[d.month]}{d.year % 100:02d}')
    out.add(f'{d.day:02d}{MON3[d.month - 1].upper()}{d.year}')
    return out


def money_minor(ev):
    e = ev.strip()
    m = re.search(r'([\d.]+)\s*(Crore|crore|Cr|Lakhs|lakhs|Lakh|lakh|Lac)\b', e)
    if m:
        mult = 10_000_000 if m.group(2).lower().startswith('cr') else 100_000
        return int(round(float(m.group(1)) * mult * 100))
    num = re.sub(r'[^\d.,]', '', e).strip('.,')
    if re.search(r',\d{2}$', num) and (re.search(r'\.\d{3}(,|$)', num) or '.' not in num) and \
            ('EUR' in e or '€' in e):  # EU 1.234,56 or 652,00
        num = num.replace('.', '').replace(',', '.')
    else:
        num = num.replace(',', '')
    if not num:
        return None
    return int(round(float(num) * 100))


CUR_MARK = {'INR': ['rs', '₹', 'inr'], 'AED': ['aed', 'dhs', 'درهم'], 'USD': ['usd', '$', 'us$'],
            'EUR': ['eur', '€'], 'GBP': ['£', 'gbp']}
CLAIM_WORDS = {'approved': ['approv', 'authori', 'sanction'],
               'paid': ['paid', 'settled', 'credited', 'transferred', 'remitted', 'disbursed'],
               'rejected': ['reject', 'repudiat', 'declin', 'not admissible', 'not payable'],
               'info_requested': ['pending', 'requir', 'need', 'submit', 'document', 'query', 'shortfall', 'awaiting'],
               'submitted': ['regist', 'receiv', 'submit', 'intimat', 'lodged', 'logged', 'filed']}
END_WORDS = {'surrendered': ['surrender'], 'cancelled': ['cancel', 'free look', 'free-look'], 'lapsed': ['lapse']}

DATE_KEYS = {'renews_on', 'start_on', 'paid_on', 'matures_on'}
MONEY_KEYS = {'premium_minor', 'sum_insured_minor', 'claim_amount_minor', 'principal_minor', 'maturity_amount_minor'}


def check_case(c, ev):
    cid = c['id']
    e = c['expect']
    v = texts(c['subject'], c['body'])
    vfrom = texts(c['from'], c['subject'], c['body'])
    name_key = 'insurer_aliases' if 'insurer_aliases' in e else 'bank_aliases'
    sender_id = re.sub(r'[^a-z0-9]', '', c['from'].lower())
    if not any(whole_ci(a, vfrom) for a in e[name_key]) and \
            not any(re.sub(r'[^a-z0-9]', '', a) in sender_id for a in e[name_key]):
        errors.append(f'{cid}: no alias of {e.get("insurer") or e.get("bank")} in mail')
    for k, val in e.items():
        if k in ('kind', 'kind_alt', 'insurer', 'insurer_aliases', 'bank', 'bank_aliases', 'country', 'policy_kind_alt'):
            continue
        if k == 'claim_status':
            if not any(w in t.lower() for w in CLAIM_WORDS[val] for t in v):
                warnings.append(f'{cid}: claim status {val} has no status word')
            continue
        if k == 'end_reason':
            if not any(w in t.lower() for w in END_WORDS[val] for t in v):
                errors.append(f'{cid}: end reason {val} has no word in mail')
            continue
        t = ev.get(k)
        if t is None:
            errors.append(f'{cid}: {k} labelled without evidence')
            continue
        if not whole(t, v):
            errors.append(f'{cid}: {k} evidence {t!r} not found as a whole word')
            continue
        if k in DATE_KEYS:
            if t not in date_forms(dt.date.fromisoformat(val)):
                errors.append(f'{cid}: {k} {val} does not render as {t!r}')
        elif k in MONEY_KEYS:
            got = money_minor(t)
            if got != val:
                errors.append(f'{cid}: {k} {val} but evidence {t!r} reads {got}')
        elif k == 'rate_bps':
            got = int(round(float(re.sub(r'[^\d.]', '', t)) * 100))
            if got != val:
                errors.append(f'{cid}: rate {val} but evidence {t!r}')
        elif k in ('policy_last4', 'last4'):
            if not re.sub(r'\W', '', t).endswith(val) or not re.fullmatch(r'\d{4}', val):
                errors.append(f'{cid}: {k} {val} vs evidence {t!r}')
        elif k == 'currency':
            if not any(m in t.lower() for m in CUR_MARK[val]):
                errors.append(f'{cid}: currency {val} vs evidence {t!r}')
        elif k == 'policy_kind':
            pass  # the cover word is present (checked above)
        else:
            errors.append(f'{cid}: unexpected label {k}')
    # Every money evidence that is labelled with a currency must share it.
    if 'currency' in e:
        for k in MONEY_KEYS & e.keys():
            t = ev.get(k, '')
            if k == 'sum_insured_minor' and 'premium_minor' in e:
                continue
            if any(ch.isdigit() for ch in t) and re.search(r'[A-Za-z₹$€£]', t) and \
                    not any(m in t.lower() for m in CUR_MARK[e['currency']]):
                errors.append(f'{cid}: {k} evidence {t!r} not in {e["currency"]}')


def check_cas(s, ev):
    sid = s['id']
    text = open(os.path.join(DIR, s['file']), encoding='utf-8').read()
    v = [text]
    sd = ev.get('_statement_date')
    if not sd or not whole(sd, v) or sd not in date_forms(dt.date.fromisoformat(s['statement_date'])):
        errors.append(f'{sid}: statement date evidence {sd!r}')
    for h in s['holdings']:
        isin = h['isin']
        e = ev[isin]
        if G.isin_check(isin[:11]) != isin[11]:
            errors.append(f'{sid}: bad ISIN check digit {isin}')
        if not whole(isin, v):
            errors.append(f'{sid}: {isin} missing')
        if text.count(isin) != 1:
            errors.append(f'{sid}: {isin} printed {text.count(isin)} times')
        for k, val in h.items():
            if k in ('isin', 'security', 'units'):
                continue
            t = e.get(k)
            if t is None or not whole(t, v):
                errors.append(f'{sid}:{isin}: {k} evidence {t!r} not found')
                continue
            if k in ('value_minor', 'face_value_minor'):
                fv = {'FVRS1000': 100000, 'FVRS10000': 1000000, 'FVRS1LAC': 10000000, 'FVRS10LAC': 100000000}
                got = fv[t] if t in fv else money_minor(t)
                if got != val:
                    errors.append(f'{sid}:{isin}: {k} {val} vs {t!r}')
            elif k == 'coupon_bps':
                if int(round(float(t) * 100)) != val:
                    errors.append(f'{sid}:{isin}: coupon {val} vs {t!r}')
            elif k == 'matures_on':
                if t not in date_forms(dt.date.fromisoformat(val)) and t != val:
                    errors.append(f'{sid}:{isin}: maturity {val} vs {t!r}')
            elif k == 'maturity_year':
                if t != str(val):
                    errors.append(f'{sid}:{isin}: maturity year {val} vs {t!r}')
            elif k == 'perpetual':
                if t.lower() != 'perpetual':
                    errors.append(f'{sid}:{isin}: perpetual vs {t!r}')
        # Units: the labelled count is printed on the holding's line or block.
        idx = text.index(isin)
        window = text[max(0, idx - 120): idx + 400]
        if not re.search(r'(?<![\d.,])' + str(h['units']) + r'(\.000)?(?![\d,])', window):
            errors.append(f'{sid}:{isin}: units {h["units"]} not near the ISIN')


def main():
    ev = json.load(open(os.path.join(DIR, 'evidence.json'), encoding='utf-8'))
    n = 0
    for f in ('insurance.json', 'deposit.json'):
        for c in json.load(open(os.path.join(DIR, f), encoding='utf-8'))['cases']:
            if c['expect'] is not None:
                check_case(c, ev[c['id']])
                n += 1
    cas = json.load(open(os.path.join(DIR, 'cas_labels.json'), encoding='utf-8'))['samples']
    for s in cas:
        check_cas(s, ev[s['id']])
    for w in warnings:
        print('warning:', w)
    for e in errors:
        print('ERROR:', e)
    print(f'checked {n} labelled mails and {len(cas)} statements: {len(errors)} errors, {len(warnings)} warnings')
    sys.exit(1 if errors else 0)


if __name__ == '__main__':
    main()
