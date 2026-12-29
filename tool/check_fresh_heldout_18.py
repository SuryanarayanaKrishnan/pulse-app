#!/usr/bin/env python3
"""Self-check for test/fixtures/fresh_heldout_18 (tool/gen_fresh_heldout_18.py).

Re-reads the written JSON and checks every label against its own mail or
statement text, whole word: dates in any common printed form, amounts in
Indian / western / European grouping or lakh / crore words, rates as
percentages, last four digits as a digit-bounded run, names as whole words,
statuses and reasons by their words, ISIN check digits. Exits 1 on any
unsupported label. Run from the repo root.
"""

import html
import json
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
DIR = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_18')
MON = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec']
MONTH = ['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august',
         'september', 'october', 'november', 'december']


def plain(s):
    s = re.sub(r'<br\s*/?>', '\n', s, flags=re.I)
    s = re.sub(r'<[^>]+>', ' ', s)
    s = html.unescape(s).replace('\xa0', ' ')
    return s.lower()


def case_text(c):
    return plain(f"{c['from']}\n{c['subject']}\n{c['body']}")


def has(text, form, numeric=False):
    f = re.escape(form.lower())
    if numeric:
        pat = rf'(?<![\d])(?<![\d][.,]){f}(?![\d])(?![.,]\d)'
    else:
        pat = rf'(?<![a-z0-9]){f}(?![a-z0-9])'
    return re.search(pat, text) is not None


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return f'{n}th'
    return f"{n}{ {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th') }"


def date_forms(iso, yearless=True):
    y, m, d = (int(x) for x in iso.split('-'))
    mon, month = MON[m - 1], MONTH[m - 1]
    yy = f'{y % 100:02d}'
    out = []
    for dd in {f'{d:02d}', str(d)}:
        for mm in {f'{m:02d}', str(m)}:
            for sep in '/-.':
                out += [f'{dd}{sep}{mm}{sep}{y}', f'{dd}{sep}{mm}{sep}{yy}']
        for mo in (mon, month):
            out += [f'{dd}-{mo}-{y}', f'{dd} {mo} {y}', f'{dd}-{mo}-{yy}', f'{dd} {mo}, {y}',
                    f'{mo} {dd}, {y}', f'{mo} {dd} {y}', f'{dd}{mo}{y}', f'{dd}{mo}{yy}']
        if yearless:
            out += [f'{dd}-{mon}', f'{dd} {mon}', f'{dd} {month}']
    out += [iso, f'{ordinal(d)} {month} {y}', f'{ordinal(d)} {mon} {y}']
    return out


def has_date(text, iso):
    return any(has(text, f) for f in date_forms(iso))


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


def group_west(n, sep=','):
    s = str(n)
    parts = []
    while len(s) > 3:
        parts.insert(0, s[-3:])
        s = s[:-3]
    parts.insert(0, s)
    return sep.join(parts)


def money_forms(minor):
    whole, frac = divmod(int(minor), 100)
    out = []
    for w, dsep in ((group_in(whole), '.'), (group_west(whole), '.'), (str(whole), '.'),
                    (group_west(whole, '.'), ',')):
        out.append(f'{w}{dsep}{frac:02d}')
        if frac == 0:
            out.append(w)
    if frac == 0:
        r = whole
        if r % 100000 == 0 or r % 50000 == 0:
            v = r / 100000
            for word in ('lakh', 'lakhs', 'lacs', 'lac'):
                out.append(f'{v:g} {word}')
        if r % 10000000 == 0:
            v = r // 10000000
            for word in ('crore', 'cr'):
                out.append(f'{v} {word}')
    return out


def has_money(text, minor):
    for f in money_forms(minor):
        if ' ' in f:
            if has(text, f):
                return True
        elif has(text, f, numeric=True):
            return True
    return False


def has_rate(text, bps):
    v = bps / 100
    forms = {f'{v:.2f}', f'{v:g}', f'{v:.1f}', f'{v:.3f}'}
    return any(re.search(rf'(?<![\d.]){re.escape(f)}\s?%', text) for f in forms)


def has_last4(text, l4):
    # the last four digits of a printed number, masked (XXXX1234) or whole
    return re.search(rf'{l4}(?!\d)', text) is not None


CUR_WORDS = {'INR': ['₹', 'rs', 'inr', 'rs.'], 'AED': ['aed', 'dhs', 'dh', 'dirham'],
             'USD': ['usd', '$', 'us$'], 'EUR': ['eur', '€'], 'GBP': ['gbp', '£']}


def has_currency(text, cur):
    for w in CUR_WORDS[cur]:
        if w in ('₹', '$', '€', '£'):
            if w in text:
                return True
        elif re.search(rf'(?<![a-z]){re.escape(w)}(?![a-z])', text):
            return True
    return False


PK_WORDS = {
    'health': ['health', 'mediclaim', 'medical', 'critical illness'],
    'motor': ['motor', 'car', 'two wheeler', 'bike', 'vehicle'],
    'life_term': ['term'],
    'life_savings': ['ulip', 'unit linked', 'endowment', 'savings plan', 'money back'],
    'travel': ['travel'],
    'home': ['home', 'householder'],
    'other': ['cyber', 'pet', 'marine', 'personal accident', 'accident', 'critical illness'],
}
KIND_WORDS = {
    'renewal_due': r'renew|due|expir',
    'premium_paid': r'received|recd|paid|payment|receipt|success',
    'policy_issued': r'issued|welcome|schedule|congratulations|enrolled|active|generated|e-policy',
    'claim_update': r'claim',
    'policy_ended': r'laps|cancel|surrender|expired|matured|ended|terminated',
}
STATUS_WORDS = {
    'submitted': r'registered|intimat|received|lodged|under process|under review',
    'info_requested': r'document|pending|query|awaited|awaiting|required',
    'approved': r'approved|authoris|authoriz',
    'paid': r'settled|paid|credited|transferred',
    'rejected': r'repudiat|rejected|declined|not admissible|denied',
}
REASON_WORDS = {'lapsed': r'laps', 'cancelled': r'cancel', 'surrendered': r'surrender'}
FD_KIND_WORDS = {
    'opened': r'open|booked|created|confirm|receipt|advice|deposit',
    'renewed': r'renew|rolled over',
    'matured': r'matur',
    'closed': r'clos|premature|broken|liquidat|withdraw',
}


def isin_ok(code):
    s = ''.join(str(int(c, 36)) for c in code[:11])
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return str((10 - total % 10) % 10) == code[11]


def name_ok(text, aliases):
    return any(re.search(rf'(^|[^a-z0-9]){re.escape(a)}($|[^a-z0-9])', text) for a in aliases)


def ins_field_ok(text, key, val, e):
    if key in ('renews_on', 'start_on', 'paid_on'):
        return has_date(text, val)
    if key in ('premium_minor', 'sum_insured_minor', 'claim_amount_minor'):
        return has_money(text, val)
    if key == 'currency':
        return has_currency(text, val)
    if key == 'policy_last4':
        return has_last4(text, val)
    if key == 'policy_kind':
        words = PK_WORDS[val] + PK_WORDS.get(e.get('policy_kind_alt') or '', [])
        return any(has(text, w) for w in words)
    if key == 'claim_status':
        return re.search(STATUS_WORDS[val], text) is not None
    if key == 'end_reason':
        return re.search(REASON_WORDS[val], text) is not None
    if key == 'kind':
        return re.search(KIND_WORDS[val], text) is not None
    if key == 'insurer':
        return name_ok(text, e['insurer_aliases'])
    return True


def dep_field_ok(text, key, val, e):
    if key in ('start_on', 'matures_on'):
        return has_date(text, val)
    if key in ('principal_minor', 'maturity_amount_minor'):
        return has_money(text, val)
    if key == 'currency':
        return has_currency(text, val)
    if key == 'last4':
        return has_last4(text, val)
    if key == 'rate_bps':
        return has_rate(text, val)
    if key == 'kind':
        return re.search(FD_KIND_WORDS[val], text) is not None
    if key == 'bank':
        return name_ok(text, e['bank_aliases'])
    return True


def cas_holding_problems(text, h):
    t = text.lower()
    probs = []
    if not isin_ok(h['isin']):
        probs.append('bad isin check digit')
    if h['isin'].lower() not in t:
        probs.append('isin not printed')
    u = h['units']
    uforms = {str(u), f'{u:,}' if isinstance(u, int) else f'{u:,.3f}', f'{u:.3f}' if isinstance(u, float) else str(u)}
    if not any(re.search(rf'(?<![\d.])(?<!\d,){re.escape(f)}(?!\d)(?!\.\d)', t) or
               re.search(rf'(?m)(?:^|,){re.escape(f)}(?:,|$)', t) for f in uforms):
        probs.append('units not printed')
    if not has_money(t, h['value_minor']):
        probs.append('value not printed')
    if 'coupon_bps' in h and not has_rate(t, h['coupon_bps']) and not re.search(
            rf'(?<![\d.]){re.escape(f"{h['coupon_bps'] / 100:.2f}")}(?!\d)', t):
        probs.append('coupon not printed')
    if 'face_value_minor' in h and not has_money(t, h['face_value_minor']):
        probs.append('face value not printed')
    if 'matures_on' in h:
        y, m, d = (int(x) for x in h['matures_on'].split('-'))
        compact = [f'{d:02d}{MON[m - 1]}{y % 100:02d}', f'{d:02d}{MON[m - 1]}{y}']
        if not has_date(t, h['matures_on']) and not any(c in t for c in compact):
            probs.append('maturity date not printed')
    if 'maturity_year' in h and str(h['maturity_year']) not in t and \
            not re.search(rf"[a-z]{{3}}{h['maturity_year'] % 100:02d}(?!\d)", t):
        probs.append('maturity year not printed')
    if h.get('perpetual') and 'perp' not in t:
        probs.append('perpetual not printed')
    return probs


def main():
    bad = []
    n = 0
    for fname, fn in (('insurance.json', ins_field_ok), ('deposit.json', dep_field_ok)):
        data = json.load(open(os.path.join(DIR, fname), encoding='utf-8'))
        ids = set()
        for c in data['cases']:
            if c['id'] in ids:
                bad.append(f"{c['id']}: duplicate id")
            ids.add(c['id'])
            e = c['expect']
            if e is None:
                continue
            text = case_text(c)
            for k, v in e.items():
                if k.endswith('_aliases') or k.endswith('_alt') or k in ('country',) or v is None:
                    continue
                n += 1
                if not fn(text, k, v, e):
                    bad.append(f"{c['id']}: {k}={v} not supported by its text")
            if fname == 'deposit.json' and e['country'] not in ('IN', 'AE'):
                bad.append(f"{c['id']}: country {e['country']}")
    cas = json.load(open(os.path.join(DIR, 'cas_labels.json'), encoding='utf-8'))
    for s in cas['samples']:
        text = open(os.path.join(DIR, s['file']), encoding='utf-8').read()
        tl = text.lower()
        if s['depository'] not in tl:
            bad.append(f"{s['id']}: depository word not printed")
        if not has_date(tl, s['statement_date']) and s['statement_date'] not in tl:
            bad.append(f"{s['id']}: statement date not printed")
        for h in s['holdings']:
            n += 1
            for p in cas_holding_problems(text, h):
                bad.append(f"{s['id']}:{h['isin']}: {p}")
        # every ISIN in the text must be labelled debt or be equity / fund
        labelled = {h['isin'] for h in s['holdings']}
        for code in set(re.findall(r'\bIN[A-Z0-9]{10}\b', text)):
            if not isin_ok(code):
                bad.append(f"{s['id']}: printed ISIN {code} has a bad check digit")
            if code not in labelled and not (code.startswith('INE') and code[7:9] in ('01', '23', '24')) \
                    and not code.startswith('INF'):
                bad.append(f"{s['id']}: unlabelled non-equity ISIN {code}")
    for b in bad:
        print('BAD', b)
    print(f'checked {n} labels / holdings; {len(bad)} problems')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
