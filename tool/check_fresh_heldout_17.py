#!/usr/bin/env python3
"""Self-check for test/fixtures/fresh_heldout_17 (Dec 29 2026).

Re-reads every label against its own mail / statement text, independently
of the generator's internals:
  * every scored label (except enum-like ones) has printed evidence, the
    evidence occurs in the subject or body as a whole word (raw text or
    the HTML-unescaped, tag-stripped text), and re-parsing the evidence
    gives the label (dates, amounts, rates, last four, cover words);
  * insurer / bank: one alias occurs whole-word in the text;
  * claim status / end reason / FD kind: the text carries words that say so;
  * currency: the labelled amount's printed currency;
  * CAS: every labelled holding's ISIN is in the statement, and its units,
    value (summed over demat accounts), coupon, face value, maturity date or
    year and perpetual flag are printed in the ISIN's own row or block.
Exits 1 and lists every problem when any label is not supported.
"""

import html
import json
import os
import re
import sys
from datetime import date

DIR = os.path.join(os.path.dirname(__file__), '..', 'test', 'fixtures',
                   'fresh_heldout_17')
MON = {m: i + 1 for i, m in enumerate(
    ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct',
     'nov', 'dec'])}
problems = []


def bad(cid, msg):
    problems.append(f'{cid}: {msg}')


def plain(t):
    t = re.sub(r'<[^>]+>', ' ', t)
    return html.unescape(t)


def whole(needle, hay):
    pat = r'(?<![A-Za-z0-9])' + re.escape(needle) + r'(?![A-Za-z0-9])'
    return re.search(pat, hay, re.I) is not None


def in_text(needle, c):
    raw = c['subject'] + '\n' + c['body']
    return whole(needle, raw) or whole(needle, plain(raw))


def parse_date(s):
    s = s.strip()
    m = re.fullmatch(r'(\d{4})-(\d{2})-(\d{2})', s)
    if m:
        return date(int(m[1]), int(m[2]), int(m[3]))
    m = re.fullmatch(r'(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})', s)
    if m:
        return date(int(m[3]), int(m[2]), int(m[1]))
    s2 = re.sub(r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun),\s*', '', s)
    m = re.fullmatch(r'(\d{1,2})(?:st|nd|rd|th)?[\s\-]?([A-Za-z]+)[\s\-,]*'
                     r'(\d{4})', s2)
    if m:
        return date(int(m[3]), MON[m[2][:3].lower()], int(m[1]))
    m = re.fullmatch(r'([A-Za-z]+)\s+(\d{1,2}),\s*(\d{4})', s2)
    if m:
        return date(int(m[3]), MON[m[1][:3].lower()], int(m[2]))
    raise ValueError(f'unparsed date {s!r}')


CUR_TOK = [('₹', 'INR'), ('Rs.', 'INR'), ('Rs', 'INR'), ('INR', 'INR'),
           ('rupees', 'INR'), ('AED', 'AED'), ('Dhs.', 'AED'), ('US$', 'USD'),
           ('USD', 'USD'), ('€', 'EUR'), ('EUR', 'EUR'), ('£', 'GBP'),
           ('SGD', 'SGD'), ('THB', 'THB')]


def parse_money(s):
    """(currency, minor) from a printed amount."""
    cur = None
    for tok, c in CUR_TOK:
        if tok in s:
            cur = c
            break
    words = re.search(r'([\d.]+)\s*(lakh|lakhs|lacs|lac|crore|cr)\b', s, re.I)
    if words:
        v = float(words[1])
        mult = 10000000 if words[2].lower().startswith('cr') else 100000
        return cur, round(v * mult * 100)
    num = re.search(r'\d[\d,.]*', s)[0].rstrip('.')
    if cur == 'EUR' and re.search(r',\d{2}$', num):
        num = num.replace('.', '').replace(',', '.')
    else:
        num = num.replace(',', '')
    if num.endswith('/-'):
        num = num[:-2]
    return cur, round(float(num) * 100)


def parse_rate(s):
    return round(float(re.search(r'\d+(?:\.\d+)?', s)[0]) * 100)


COVER_WORDS = [
    ('critical illness', 'health'), ('personal accident', 'other'),
    ('group health', 'health'), ('group mediclaim', 'health'),
    ('employee group medical', 'health'), ('two wheeler', 'motor'),
    ('bike', 'motor'), ('private car', 'motor'), ('motor', 'motor'),
    ('car insurance', 'motor'), ('term', 'life_term'),
    ('unit linked', 'life_savings'), ('ulip', 'life_savings'),
    ('endowment', 'life_savings'), ('savings plan', 'life_savings'),
    ('travel', 'travel'), ('home', 'home'), ('householder', 'home'),
    ('cyber', 'other'), ('pet', 'other'), ('mediclaim', 'health'),
    ('health', 'health'),
]


def cover_kind(word):
    w = word.lower()
    for k, v in COVER_WORDS:
        if k in w:
            return v
    return None


STATUS_WORDS = {
    'submitted': r'registered|received|intimation|allotted|submitted',
    'info_requested': r'documents|pending|deficiency|on hold|upload',
    'approved': r'approved|authoris|sanction',
    'paid': r'credited|settled|paid',
    'rejected': r'repudiat|rejected|not admissible|not payable',
}
END_WORDS = {'surrendered': r'surrender', 'cancelled': r'cancel',
             'lapsed': r'lapse'}
FD_KIND_WORDS = {
    'opened': r'open|booked|booking|created|placement',
    'renewed': r'renew|roll(ed)? over|auto renewal',
    'matured': r'matur',
    'closed': r'clos|broken|premature',
}
INS_KEYS = {'kind', 'kind_alt', 'insurer', 'insurer_aliases', 'policy_kind',
            'policy_kind_alt', 'renews_on', 'start_on', 'paid_on',
            'premium_minor', 'currency', 'sum_insured_minor', 'policy_last4',
            'claim_status', 'claim_amount_minor', 'end_reason'}
DEP_KEYS = {'kind', 'kind_alt', 'bank', 'bank_aliases', 'country', 'currency',
            'principal_minor', 'rate_bps', 'start_on', 'matures_on',
            'maturity_amount_minor', 'last4'}
NEEDS_EVIDENCE = {'renews_on', 'start_on', 'paid_on', 'premium_minor',
                  'sum_insured_minor', 'policy_last4', 'claim_amount_minor',
                  'policy_kind', 'principal_minor', 'rate_bps',
                  'maturity_amount_minor', 'last4'}
DATE_KEYS = {'renews_on', 'start_on', 'paid_on', 'matures_on'}
MONEY_KEYS = {'premium_minor', 'sum_insured_minor', 'claim_amount_minor',
              'principal_minor', 'maturity_amount_minor'}


def check_common(c, keys, name_key):
    e = c['expect']
    cid = c['id']
    for k in e:
        if k not in keys:
            bad(cid, f'unknown label {k}')
    for k, v in e.items():
        if k in NEEDS_EVIDENCE or k == 'matures_on':
            ev = c['evidence'].get(k)
            if ev is None:
                bad(cid, f'{k} has no evidence')
                continue
            if not in_text(ev, c):
                bad(cid, f'{k} evidence {ev!r} not in text (whole word)')
            try:
                if k in DATE_KEYS:
                    if parse_date(ev).isoformat() != v:
                        bad(cid, f'{k} {v} != parsed {ev!r}')
                elif k in MONEY_KEYS:
                    cur, minor = parse_money(ev)
                    if minor != v:
                        bad(cid, f'{k} {v} != parsed {ev!r} ({minor})')
                    if k in ('premium_minor', 'claim_amount_minor',
                             'principal_minor', 'maturity_amount_minor') \
                            and e.get('currency') and cur and \
                            cur != e['currency']:
                        bad(cid, f'currency {e["currency"]} != {cur} in {ev!r}')
                elif k == 'rate_bps':
                    if parse_rate(ev) != v:
                        bad(cid, f'rate {v} != {ev!r}')
                elif k in ('policy_last4', 'last4'):
                    tail = re.sub(r'[^A-Za-z0-9]', '', ev)[-4:].upper()
                    if tail != str(v).upper():
                        bad(cid, f'{k} {v} != tail of {ev!r}')
                elif k == 'policy_kind':
                    ck = cover_kind(ev)
                    if ck not in (v, e.get('policy_kind_alt')):
                        bad(cid, f'policy_kind {v} not what {ev!r} names')
            except Exception as x:  # noqa: BLE001
                bad(cid, f'{k}: {x}')
    aliases = e[name_key + '_aliases']
    if not any(in_text(a, c) for a in aliases):
        bad(cid, f'no {name_key} alias {aliases} in text')
    if e[name_key].lower() not in aliases:
        bad(cid, f'{name_key} {e[name_key]} missing from its aliases')


def check_insurance(cases):
    ids = set()
    for c in cases:
        if c['id'] in ids:
            bad(c['id'], 'duplicate id')
        ids.add(c['id'])
        e = c['expect']
        if e is None:
            continue
        check_common(c, INS_KEYS, 'insurer')
        txt = plain(c['subject'] + '\n' + c['body'])
        if e['kind'] == 'claim_update':
            if not re.search(STATUS_WORDS[e['claim_status']], txt, re.I):
                bad(c['id'], f'claim status {e["claim_status"]} not said')
        elif 'claim_status' in e:
            bad(c['id'], 'claim status on a non-claim')
        if e['kind'] == 'policy_ended':
            if not re.search(END_WORDS[e['end_reason']], txt, re.I):
                bad(c['id'], f'end reason {e["end_reason"]} not said')
        elif 'end_reason' in e:
            bad(c['id'], 'end reason on a non-ended policy')
        if e['kind'] != 'premium_paid' and 'paid_on' in e:
            bad(c['id'], 'paid_on outside a receipt')
        if ('premium_minor' in e or 'claim_amount_minor' in e) != \
                ('currency' in e):
            bad(c['id'], 'currency without an amount or the other way')


def check_deposits(cases):
    ids = set()
    for c in cases:
        if c['id'] in ids:
            bad(c['id'], 'duplicate id')
        ids.add(c['id'])
        e = c['expect']
        if e is None:
            continue
        check_common(c, DEP_KEYS, 'bank')
        txt = plain(c['subject'] + '\n' + c['body'])
        if not re.search(FD_KIND_WORDS[e['kind']], txt, re.I):
            bad(c['id'], f'kind {e["kind"]} not said')
        if 'notice' in c['tags'] and e['kind'] != 'renewed':
            bad(c['id'], 'notice not labelled renewed')
        if 'notice' in c['tags'] and not re.search(
                r'auto(matically)?[ -]?renew|renewed automatically|roll over|auto renewal', txt,
                re.I):
            bad(c['id'], 'notice without automatic renewal words')
        if e.get('country') == 'AE' and e['bank'] in ('HSBC',
                                                      'Standard Chartered'):
            if not re.search(r'\bUAE\b|United Arab Emirates', txt):
                bad(c['id'], 'country AE not stated for a multinational')
        if ('principal_minor' in e or 'maturity_amount_minor' in e) != \
                ('currency' in e):
            bad(c['id'], 'currency without an amount or the other way')


ISIN_RE = re.compile(r'\bIN[A-Z0-9]{10}\b')


def num_tokens(s):
    out = []
    for t in re.findall(r'(?<![\w.])\d[\d,]*(?:\.\d+)?(?![\w])', s):
        try:
            out.append(float(t.replace(',', '')))
        except ValueError:
            pass
    return out


def dates_in(s):
    found = set()
    for m in re.finditer(r'\b\d{4}-\d{2}-\d{2}\b|\b\d{1,2}[/.\-]\d{1,2}[/.\-]'
                         r'\d{4}\b|\b\d{1,2}[\s\-]?[A-Za-z]{3}[A-Za-z]*[\s\-]?'
                         r'\d{4}\b', s):
        try:
            found.add(parse_date(m[0].replace('-', ' ') if re.search(
                '[A-Za-z]', m[0]) else m[0]))
        except Exception:  # noqa: BLE001
            pass
    return found


def check_cas(samples):
    for s in samples:
        text = open(os.path.join(DIR, s['file']), encoding='utf-8').read()
        sid = s['id']
        dep = s['depository'].upper()
        if dep not in text:
            bad(sid, f'depository {dep} not named')
        sd = date.fromisoformat(s['statement_date'])
        if sd not in dates_in(text):
            bad(sid, f'statement date {sd} not printed')
        # blocks: from each ISIN to the next ISIN
        # a block runs from the start of the ISIN's line to the start of
        # the next ISIN's line (a value printed before the ISIN on its own
        # line counts; a block of key/value lines after it too)
        marks = [(text.rfind('\n', 0, m.start()) + 1, m[0])
                 for m in ISIN_RE.finditer(text)]
        blocks = {}
        for j, (pos, isin) in enumerate(marks):
            end = marks[j + 1][0] if j + 1 < len(marks) else len(text)
            blocks.setdefault(isin, []).append(text[pos:end])
        n_eq = sum(1 for _, i in marks if i.startswith('INE') and
                   i[8:10] == '01')
        for h in s['holdings']:
            isin = h['isin']
            hid = f'{sid}:{isin}'
            bl = blocks.get(isin)
            if not bl:
                bad(hid, 'ISIN not in statement')
                continue
            nums = [num_tokens(b.replace(isin, ' ')) for b in bl]

            def sums_to(target, tol):
                if len(nums) == 1:
                    return any(abs(x - target) < tol for x in nums[0])
                if len(nums) == 2:
                    return any(abs(a + b - target) < tol for a in nums[0]
                               for b in nums[1])
                return False
            if not sums_to(h['units'], 0.0005):
                bad(hid, f'units {h["units"]} not printed')
            if not sums_to(h['value_minor'] / 100, 0.005):
                bad(hid, f'value {h["value_minor"]} not printed')
            joined = '\n'.join(bl)
            if 'coupon_bps' in h:
                c = f'{h["coupon_bps"] / 100:.2f}'
                tbill = h['coupon_bps'] == 0 and re.search(
                    r'\bDTB\b|T-?Bill', joined, re.I)
                if not tbill and not re.search(
                        r'(?<![\d.])' + re.escape(c) + r'(?!\d)', joined):
                    bad(hid, f'coupon {c} not printed')
            if 'face_value_minor' in h and not any(
                    abs(x - h['face_value_minor'] / 100) < 0.005
                    for x in sum(nums, [])):
                bad(hid, 'face value not printed')
            if 'matures_on' in h and date.fromisoformat(h['matures_on']) \
                    not in dates_in(joined):
                bad(hid, f'maturity {h["matures_on"]} not printed')
            if 'maturity_year' in h and not re.search(
                    rf'\b{h["maturity_year"]}\b', joined):
                bad(hid, 'maturity year not printed')
            if h.get('perpetual') and 'perpetual' not in joined.lower():
                bad(hid, 'perpetual not printed')
            if h['security'] not in ('corporateBond', 'government',
                                     'goldBond'):
                bad(hid, 'bad security')
        del n_eq


def main():
    ins = json.load(open(os.path.join(DIR, 'insurance.json'),
                         encoding='utf-8'))['cases']
    dep = json.load(open(os.path.join(DIR, 'deposit.json'),
                         encoding='utf-8'))['cases']
    cas = json.load(open(os.path.join(DIR, 'cas_labels.json'),
                         encoding='utf-8'))['samples']
    check_insurance(ins)
    check_deposits(dep)
    check_cas(cas)
    n_labels = sum(len(c['expect']) for c in ins + dep if c['expect']) + \
        sum(len(h) for s in cas for h in s['holdings'])
    if problems:
        print('\n'.join(problems))
        print(f'{len(problems)} problems')
        sys.exit(1)
    print(f'OK: {len(ins)} insurance, {len(dep)} deposit cases, {len(cas)} '
          f'CAS statements, {n_labels} labels checked')


if __name__ == '__main__':
    main()
