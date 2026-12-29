#!/usr/bin/env python3
"""Self-check for test/fixtures/fresh_heldout_20 (run after the generator).

    python3 tool/check_fresh_heldout_20.py

For every labelled field the generator records the exact string it printed
(evidence). This script parses that string on its own (dates, amounts,
rates, last four, currency words) and checks that
  * the parsed value equals the label,
  * the string appears in the mail (from + subject + body, HTML tags
    stripped and entities decoded) as a whole word,
  * every printed field has a label and every label has evidence,
  * the insurer / bank label has an alias that appears in the mail,
  * kind, policy kind, claim status and end reason labels are backed by a
    word of that meaning in the mail,
  * CAS ISINs are well formed (check digit), and each holding's units,
    value, coupon, face value and maturity print near its ISIN.
Exits 1 on any problem.
"""

import datetime as dt
import html
import json
import os
import re
import sys
from decimal import Decimal

DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'test', 'fixtures',
                   'fresh_heldout_20')
problems = []


def bad(cid, msg):
    problems.append(f'{cid}: {msg}')


def norm_text(c):
    body = c['body']
    if '<html' in body.lower() or '<table' in body.lower() or '<p' in body.lower():
        body = re.sub(r'<[^>]+>', ' ', body)
    t = f"{c['from']}\n{c['subject']}\n{body}"
    t = html.unescape(t).replace('\xa0', ' ')
    return t


def whole(needle, hay):
    n = needle.replace('\xa0', ' ')
    return re.search(r'(?<![A-Za-z0-9])' + re.escape(n) + r'(?![A-Za-z0-9])', hay, re.I) is not None


DATE_FORMATS = ['%d-%m-%Y', '%d/%m/%Y', '%d.%m.%Y', '%d %b %Y', '%d-%b-%Y', '%d %B %Y', '%B %d, %Y',
                '%b %d, %Y', '%Y-%m-%d', '%d-%m-%y', '%d/%m/%y', '%d-%b-%y', '%a, %d %b %Y',
                '%d%b%y', '%d%b%Y', '%d %B, %Y']


def parse_date(s):
    t = re.sub(r'(\d)(st|nd|rd|th)\b', r'\1', s.strip())
    got = set()
    for f in DATE_FORMATS:
        try:
            got.add(dt.datetime.strptime(t, f).date())
        except ValueError:
            pass
    if len(got) != 1:
        return None
    return got.pop().isoformat()


CUR_TOKENS = [('US$', 'USD'), ('USD', 'USD'), ('$', 'USD'), ('₹', 'INR'), ('INR', 'INR'), ('Rs', 'INR'),
              ('AED', 'AED'), ('Dirhams', 'AED'), ('Dhs', 'AED'), ('Dh', 'AED'), ('€', 'EUR'), ('EUR', 'EUR'),
              ('£', 'GBP'), ('GBP', 'GBP'), ('SAR', 'SAR')]


def currency_of(s):
    for tok, code in CUR_TOKENS:
        if tok in s:
            return code
    return None


def parse_amount(s):
    t = re.sub(r'(?i)(US\$|USD|Rs\.?|INR|₹|AED|Dirhams|Dhs|Dh|EUR|€|GBP|£|SAR|\$|/-)', ' ', s)
    m = re.search(r'(?i)(\d[\d.,]*)\s*(crore|cr|lakhs|lakh|lacs|lac|million|mn)?\b', t)
    if not m:
        return None
    n, word = m.group(1).rstrip('.,'), (m.group(2) or '').lower()
    if ',' in n and '.' in n:
        dec = ',' if n.rfind(',') > n.rfind('.') else '.'
    elif ',' in n:
        dec = ',' if re.fullmatch(r'\d+,\d{2}', n) else None
    elif '.' in n:
        parts = n.split('.')
        dec = None if (len(parts) > 2 or len(parts[-1]) == 3) and not word else '.'
    else:
        dec = None
    if dec == ',':
        n = n.replace('.', '').replace(',', '.')
    elif dec == '.':
        n = n.replace(',', '')
    else:
        n = n.replace(',', '').replace('.', '')
    v = Decimal(n)
    mult = {'crore': 10_000_000, 'cr': 10_000_000, 'lakhs': 100_000, 'lakh': 100_000, 'lacs': 100_000,
            'lac': 100_000, 'million': 1_000_000, 'mn': 1_000_000}.get(word, 1)
    return int((v * mult * 100).to_integral_value())


def parse_rate(s):
    m = re.search(r'(\d+(?:\.\d+)?)', s)
    return int((Decimal(m.group(1)) * 100).to_integral_value()) if m else None


def last4(s):
    return ''.join(ch for ch in s if ch.isalnum())[-4:].upper()


KIND_WORDS = {
    'renewal_due': ['renew', 'due', 'expir', 'reminder'],
    'premium_paid': ['paid', 'received', 'receipt', 'success', 'debit', 'payment', 'executed', 'thank you'],
    'policy_issued': ['issued', 'welcome', 'active', 'certificate', 'thank you for buying', 'renewed', 'starts'],
    'claim_update': ['claim'],
    'policy_ended': ['cancel', 'surrender', 'laps', 'expired'],
}
PK_WORDS = {
    'health': ['health', 'mediclaim', 'medical', 'critical illness'],
    'life_term': ['term', 'family takaful'],
    'life_savings': ['ulip', 'unit linked', 'unit-linked', 'endowment', 'savings', 'money back'],
    'motor': ['motor', 'car', 'two wheeler', 'two-wheeler', 'bike'],
    'home': ['home', 'householder', 'griha'],
    'travel': ['travel'],
    'other': ['cyber', 'pet', 'accident'],
}
STATUS_WORDS = {
    'submitted': ['received', 'registered', 'lodged'],
    'info_requested': ['documents', 'query', 'pending', 'information'],
    'approved': ['approved', 'authorisation', 'sanctioned'],
    'paid': ['settled', 'credited', 'paid'],
    'rejected': ['repudiated', 'rejected', 'not admissible', 'declined'],
}
REASON_WORDS = {'surrendered': ['surrender'], 'cancelled': ['cancel'], 'lapsed': ['laps']}
FD_KIND_WORDS = {
    'opened': ['opened', 'booked', 'confirm', 'placed', 'new'],
    'renewed': ['renew', 'rolled over'],
    'matured': ['matur'],
    'closed': ['clos', 'liquidation'],
}

INS_FIELDS = {'renews_on', 'start_on', 'paid_on', 'premium_minor', 'sum_insured_minor', 'policy_last4',
              'claim_amount_minor', 'policy_kind', 'end_reason'}
DEP_FIELDS = {'principal_minor', 'rate_bps', 'start_on', 'matures_on', 'maturity_amount_minor', 'last4'}


def has_word(phrase, words):
    p = phrase.lower()
    return any(w in p for w in words)


def check_ins(c, text):
    e, ev, cid = c['expect'], c.get('evidence', {}), c['id']
    for f, s in ev.items():
        if not whole(s, text):
            bad(cid, f'evidence for {f} not printed: {s!r}')
    if not any(whole(a, text) for a in e['insurer_aliases']):
        bad(cid, f"no insurer alias in mail ({e['insurer_aliases']})")
    if not has_word(ev.get('kind', ''), KIND_WORDS[e['kind']] + KIND_WORDS.get(e.get('kind_alt', ''), [])):
        bad(cid, f"kind {e['kind']} not backed: {ev.get('kind')!r}")
    for f in INS_FIELDS:
        if (f in ev) != (f in e):
            if f == 'end_reason' and 'end_reason' not in ev and 'end_reason' not in e:
                continue
            bad(cid, f'field {f}: evidence {f in ev} label {f in e}')
    if 'policy_kind' in e:
        ok = has_word(ev['policy_kind'], PK_WORDS[e['policy_kind']]) or \
            (e.get('policy_kind_alt') and has_word(ev['policy_kind'], PK_WORDS[e['policy_kind_alt']]))
        if not ok:
            bad(cid, f"policy_kind {e['policy_kind']} not backed by {ev['policy_kind']!r}")
    for f in ('renews_on', 'start_on', 'paid_on'):
        if f in e and parse_date(ev[f]) != e[f]:
            bad(cid, f'{f}: {ev[f]!r} parses {parse_date(ev[f])} label {e[f]}')
    for f in ('premium_minor', 'sum_insured_minor', 'claim_amount_minor'):
        if f in e and parse_amount(ev[f]) != e[f]:
            bad(cid, f'{f}: {ev[f]!r} parses {parse_amount(ev[f])} label {e[f]}')
    src = next((ev[f] for f in ('premium_minor', 'claim_amount_minor', 'sum_insured_minor') if f in ev), None)
    if src is not None:
        if currency_of(src) != e.get('currency'):
            bad(cid, f"currency: {src!r} reads {currency_of(src)} label {e.get('currency')}")
    elif 'currency' in e:
        bad(cid, 'currency labelled with no amount')
    if 'policy_last4' in e and last4(ev['policy_last4']) != e['policy_last4']:
        bad(cid, f"policy_last4 {e['policy_last4']} vs {ev['policy_last4']!r}")
    if e['kind'] == 'claim_update':
        if not has_word(ev.get('claim_status', ''), STATUS_WORDS[e['claim_status']]):
            bad(cid, f"claim_status {e['claim_status']} not backed: {ev.get('claim_status')!r}")
    elif 'claim_status' in e:
        bad(cid, 'claim_status on a non-claim')
    if 'end_reason' in e and not has_word(ev['end_reason'], REASON_WORDS[e['end_reason']]):
        bad(cid, f"end_reason {e['end_reason']} not backed: {ev['end_reason']!r}")
    if e['kind'] == 'policy_ended' and 'end_reason' not in e and e.get('kind_alt') != 'renewal_due':
        bad(cid, 'ended without reason must be an expiry (kind_alt renewal_due)')


def check_dep(c, text):
    e, ev, cid = c['expect'], c.get('evidence', {}), c['id']
    for f, s in ev.items():
        if not whole(s, text):
            bad(cid, f'evidence for {f} not printed: {s!r}')
    if not any(whole(a, text) for a in e['bank_aliases']):
        bad(cid, f"no bank alias in mail ({e['bank_aliases']})")
    if not has_word(ev.get('kind', ''), FD_KIND_WORDS[e['kind']] + FD_KIND_WORDS.get(e.get('kind_alt', ''), [])):
        bad(cid, f"kind {e['kind']} not backed: {ev.get('kind')!r}")
    for f in DEP_FIELDS:
        lab = f in e
        evd = f in ev and not (f == 'maturity_amount_minor' and e['kind'] == 'closed')
        if lab != evd:
            bad(cid, f'field {f}: evidence {evd} label {lab}')
    for f in ('start_on', 'matures_on'):
        if f in e and parse_date(ev[f]) != e[f]:
            bad(cid, f'{f}: {ev[f]!r} parses {parse_date(ev[f])} label {e[f]}')
    for f in ('principal_minor', 'maturity_amount_minor'):
        if f in e and parse_amount(ev[f]) != e[f]:
            bad(cid, f'{f}: {ev[f]!r} parses {parse_amount(ev[f])} label {e[f]}')
    src = next((ev[f] for f in ('principal_minor', 'maturity_amount_minor') if f in ev), None)
    if src is not None and currency_of(src) != e.get('currency'):
        bad(cid, f"currency: {src!r} reads {currency_of(src)} label {e.get('currency')}")
    if 'rate_bps' in e and parse_rate(ev['rate_bps']) != e['rate_bps']:
        bad(cid, f"rate {ev['rate_bps']!r} vs {e['rate_bps']}")
    if 'last4' in e and last4(ev['last4']) != e['last4']:
        bad(cid, f"last4 {e['last4']} vs {ev['last4']!r}")
    if e['country'] not in ('IN', 'AE'):
        bad(cid, 'country')
    if e.get('currency') == 'INR' and e['country'] != 'IN' or e.get('currency') == 'AED' and e['country'] != 'AE':
        bad(cid, 'country / currency mismatch')


def isin_ok(s):
    if not re.fullmatch(r'[A-Z]{2}[A-Z0-9]{9}\d', s):
        return False
    digits = ''.join(str(int(ch, 36)) for ch in s[:-1])
    total = 0
    for i, ch in enumerate(reversed(digits)):
        v = int(ch)
        if i % 2 == 0:
            v *= 2
            if v > 9:
                v -= 9
        total += v
    return (10 - total % 10) % 10 == int(s[-1])


def check_cas():
    labels = json.load(open(os.path.join(DIR, 'cas_labels.json'), encoding='utf-8'))
    for s in labels['samples']:
        text = open(os.path.join(DIR, s['file']), encoding='utf-8').read()
        lines = text.split('\n')
        sid = s['id']
        if parse_date(s['statement_date_evidence']) != s['statement_date'] or not whole(s['statement_date_evidence'], text):
            bad(sid, 'statement date evidence')
        if s['depository'] not in ('nsdl', 'cdsl') or s['depository'].upper() not in text:
            bad(sid, 'depository')
        for h in s['holdings']:
            isin = h['isin']
            if not isin_ok(isin):
                bad(sid, f'bad ISIN {isin}')
            idx = [i for i, l in enumerate(lines) if isin in l]
            if not idx:
                bad(sid, f'{isin} not printed')
                continue
            windows = ['\n'.join(lines[max(0, i - 2):i + 7]) for i in idx]
            evr = h['evidence']

            def near(v):
                return any(whole(v, w) for w in windows)
            for f in ('units', 'value'):
                if f not in evr or not near(evr[f]):
                    bad(sid, f'{isin} {f} not near ISIN: {evr.get(f)!r}')
            if abs(float(evr['units'].replace(',', '')) - h['units']) > 0.0005:
                bad(sid, f"{isin} units {evr['units']} vs {h['units']}")
            if parse_amount(evr['value']) != h['value_minor']:
                bad(sid, f"{isin} value {evr['value']} vs {h['value_minor']}")
            if 'coupon_bps' in h:
                if not near(evr['coupon']) or parse_rate(evr['coupon']) != h['coupon_bps']:
                    bad(sid, f'{isin} coupon')
            if 'face_value_minor' in h:
                if not near(evr['face']) or parse_amount(evr['face']) != h['face_value_minor']:
                    bad(sid, f'{isin} face')
            if 'matures_on' in h:
                if not near(evr['mat']) or parse_date(evr['mat']) != h['matures_on']:
                    bad(sid, f"{isin} maturity {evr.get('mat')!r} vs {h['matures_on']}")
            if 'maturity_year' in h:
                if not near(evr['year']) or int(evr['year']) != h['maturity_year']:
                    bad(sid, f'{isin} maturity year')
            if h.get('perpetual') and not near(evr['perpetual']):
                bad(sid, f'{isin} perpetual')
            if h['security'] not in ('corporateBond', 'government', 'goldBond'):
                bad(sid, f'{isin} security')
    return labels


def main():
    ins = json.load(open(os.path.join(DIR, 'insurance.json'), encoding='utf-8'))['cases']
    dep = json.load(open(os.path.join(DIR, 'deposit.json'), encoding='utf-8'))['cases']
    ids = [c['id'] for c in ins + dep]
    if len(ids) != len(set(ids)):
        problems.append('duplicate ids')
    for c in ins:
        if c['expect'] is not None:
            check_ins(c, norm_text(c))
    for c in dep:
        if c['expect'] is not None:
            check_dep(c, norm_text(c))
    labels = check_cas()
    summary = {
        'insurance positives': sum(1 for c in ins if c['expect']),
        'insurance negatives': sum(1 for c in ins if not c['expect']),
        'deposit positives': sum(1 for c in dep if c['expect']),
        'deposit negatives': sum(1 for c in dep if not c['expect']),
        'cas statements': len(labels['samples']),
        'cas debt holdings': sum(len(s['holdings']) for s in labels['samples']),
    }
    for k, v in summary.items():
        print(f'{k}: {v}')
    if problems:
        print(f'\n{len(problems)} problems:')
        for p in problems:
            print(' ', p)
        sys.exit(1)
    print('\nall labels supported by their own text')


if __name__ == '__main__':
    main()
