#!/usr/bin/env python3
"""Self-check for fresh held-out batch 19 (test/fixtures/fresh_heldout_19).

Re-reads every fixture and checks each label against its own mail or
statement text, whole word: insurer / bank aliases, dates in any printed
format, amounts in any printed grouping, rates, last four characters,
claim status / end reason / kind cue words, policy kind words and, for CAS,
ISIN, units, value, coupon, face value, maturity and statement date.
Exits non-zero and lists every problem. Reads nothing but the fixtures.
"""
import datetime as dt
import html
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_19')
MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
MONTH = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September',
         'October', 'November', 'December']
problems = []


def plain(c):
    t = c['subject'] + '\n' + c['body']
    t = re.sub(r'<[^>]+>', ' ', t)
    return html.unescape(t)


def ww(needle, text):
    return re.search(r'(?<![a-z0-9])' + re.escape(needle.lower()) + r'(?![a-z0-9])', text.lower()) is not None


def date_forms(s):
    d = dt.date.fromisoformat(s)
    dd, mm, yy = d.day, d.month, d.year
    suf = 'th' if 10 <= dd % 100 <= 20 else {1: 'st', 2: 'nd', 3: 'rd'}.get(dd % 10, 'th')
    return {f'{dd:02d}/{mm:02d}/{yy}', f'{dd:02d}-{mm:02d}-{yy}', f'{dd:02d}.{mm:02d}.{yy}',
            f'{dd:02d}-{MON[mm-1]}-{yy}', f'{dd} {MON[mm-1]} {yy}', f'{dd} {MONTH[mm-1]} {yy}',
            f'{MONTH[mm-1]} {dd}, {yy}', f'{MON[mm-1]} {dd}, {yy}', f'{yy}-{mm:02d}-{dd:02d}',
            f'{dd}{suf} {MONTH[mm-1]} {yy}', f'{dd:02d}-{MON[mm-1]}-{yy % 100:02d}',
            f'{dd:02d}{MON[mm-1].upper()}{yy}', f'{mm:02d}/{dd:02d}/{yy}'}


def has_date(s, text):
    low = text.lower()
    return any(re.search(r'(?<![0-9])' + re.escape(f.lower()) + r'(?![0-9])', low) for f in date_forms(s))


def g_ind(n):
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


def amount_forms(minor):
    whole, frac = divmod(minor, 100)
    out = set()
    for base in (g_ind(whole), f'{whole:,}', str(whole), f'{whole:,}'.replace(',', ' ')):
        out.add(f'{base}.{frac:02d}')
        if frac == 0:
            out.add(base)
        elif frac % 10 == 0:
            out.add(f'{base}.{frac // 10}')
    out.add(f'{whole:,}'.replace(',', '.') + f',{frac:02d}')
    rupees = whole
    if frac == 0:
        if rupees % 10000000 == 0:
            out.add(f'{rupees // 10000000} crore')
        if rupees % 50000 == 0 and rupees >= 100000:
            out.add(f'{rupees / 100000:g} lakh')
    return out


def has_amount(minor, text):
    low = text.lower()
    for f in amount_forms(minor):
        if re.search(r'(?<!\d)(?<!\d[.,])' + re.escape(f.lower()) + r'(?![\d]|[.,]\d)', low):
            return True
    return False


CUR_CUE = {'INR': r'(rs\.?|₹|inr|rupee)', 'AED': r'(aed|dhs|dirham)', 'USD': r'(usd|us\$|\$)',
           'EUR': r'(eur|€)', 'GBP': r'(gbp|£)'}
KIND_WORDS = {
    'health': ['health', 'mediclaim', 'medical', 'critical illness', 'hospitalisation'],
    'life_term': ['term', 'family takaful protection'],
    'life_savings': ['ulip', 'unit linked', 'endowment', 'money back', 'savings plan', 'savings'],
    'motor': ['car', 'motor', 'two wheeler', 'bike', 'private car'],
    'home': ['home', 'householder'],
    'travel': ['travel', 'trip'],
    'other': ['cyber', 'pet', 'personal accident'],
}
STATUS_WORDS = {
    'submitted': ['registered', 'received', 'submitted', 'under review', 'with our surveyor'],
    'info_requested': ['pending', 'required', 'requirement', 'awaiting'],
    'approved': ['approved', 'authorised', 'authorisation'],
    'paid': ['settled', 'paid', 'reimbursed', 'transferred'],
    'rejected': ['repudiated', 'rejected', 'declined'],
}
END_WORDS = {'lapsed': ['lapsed'], 'surrendered': ['surrendered', 'surrender'], 'cancelled': ['cancelled', 'cancellation']}
KIND_CUE = {
    'renewal_due': ['renew', 'renewal', 'due', 'expires', 'expiring', 'expiry', 'ends'],
    'premium_paid': ['received', 'paid', 'debited', 'collected', 'payment'],
    'policy_issued': ['issued', 'active', 'enrolled', 'confirmed', 'welcome', 'congratulations'],
    'claim_update': ['claim', 'cashless'],
    'policy_ended': ['lapsed', 'surrendered', 'cancelled', 'cancellation', 'surrender'],
}


def any_word(words, text):
    return any(ww(w, text) for w in words)


def last4_ok(l4, text):
    return re.search(re.escape(l4) + r'(?![A-Za-z0-9])', text, re.I) is not None


def check_mail(c, kind_type):
    t = plain(c)
    full = c['from'] + '\n' + t
    e = c['expect']
    cid = c['id']

    def bad(msg):
        problems.append(f'{cid}: {msg}')

    names = e['insurer_aliases'] if kind_type == 'ins' else e['bank_aliases']
    if not any(ww(a, full) for a in names):
        bad(f'no alias of {names} in mail')
    for k in ('renews_on', 'start_on', 'paid_on', 'matures_on'):
        if e.get(k) and not has_date(e[k], t):
            bad(f'{k} {e[k]} not printed')
    for k in ('premium_minor', 'sum_insured_minor', 'claim_amount_minor', 'principal_minor', 'maturity_amount_minor'):
        if e.get(k) is not None and not has_amount(e[k], t):
            bad(f'{k} {e[k]} not printed')
    if e.get('currency') and not re.search(CUR_CUE[e['currency']], t.lower()):
        bad(f'currency {e["currency"]} has no cue')
    if 'currency' in e and not any(e.get(k) is not None for k in ('premium_minor', 'sum_insured_minor', 'claim_amount_minor', 'principal_minor', 'maturity_amount_minor')):
        if kind_type == 'ins':
            bad('currency labelled without an amount')
    l4 = e.get('policy_last4') or e.get('last4')
    if l4 and not last4_ok(l4, t):
        bad(f'last4 {l4} not printed')
    if e.get('policy_kind') and not any_word(KIND_WORDS[e['policy_kind']] + KIND_WORDS.get(e.get('policy_kind_alt') or '', []), t):
        bad(f'policy_kind {e["policy_kind"]} has no kind word')
    if e.get('claim_status') and not any_word(STATUS_WORDS[e['claim_status']], t):
        bad(f'claim_status {e["claim_status"]} has no cue')
    if e.get('end_reason') and not any_word(END_WORDS[e['end_reason']], t):
        bad(f'end_reason {e["end_reason"]} has no cue')
    if kind_type == 'ins' and not any_word(KIND_CUE[e['kind']], t):
        bad(f'kind {e["kind"]} has no cue')
    if e.get('rate_bps'):
        b = e['rate_bps']
        forms = {f'{b / 100:.2f}', f'{b / 100:g}'}
        if not any(re.search(r'(?<![\d.])' + re.escape(f) + r'(?![\d])', t) for f in forms):
            bad(f'rate {b} not printed')
    if kind_type == 'dep' and e.get('country') not in ('IN', 'AE'):
        bad('country')


def main():
    ins = json.load(open(os.path.join(DIR, 'insurance.json'), encoding='utf-8'))['cases']
    dep = json.load(open(os.path.join(DIR, 'deposit.json'), encoding='utf-8'))['cases']
    ids = [c['id'] for c in ins + dep]
    if len(ids) != len(set(ids)):
        problems.append('duplicate ids')
    for c in ins:
        if c['expect']:
            check_mail(c, 'ins')
    for c in dep:
        if c['expect']:
            check_mail(c, 'dep')
    cas = json.load(open(os.path.join(DIR, 'cas_labels.json'), encoding='utf-8'))['samples']
    for s in cas:
        text = open(os.path.join(DIR, s['file']), encoding='utf-8').read()
        sid = s['id']
        if not has_date(s['statement_date'], text):
            problems.append(f'{sid}: statement_date not printed')
        cue = 'national securities depository' if s['depository'] == 'nsdl' else 'central depository services'
        if cue not in text.lower():
            problems.append(f'{sid}: depository cue missing')
        for h in s['holdings']:
            hid = f'{sid}:{h["isin"]}'
            if text.count(h['isin']) != 1:
                problems.append(f'{hid}: ISIN printed {text.count(h["isin"])} times')
                continue
            if not has_amount(h['value_minor'], text):
                problems.append(f'{hid}: value not printed')
            u = h['units']
            if not any(re.search(r'(?<!\d)(?<!\d[.,])' + re.escape(f) + r'(?![\d]|[.,]\d)', text) for f in {str(u), f'{u:,}'}):
                problems.append(f'{hid}: units not printed')
            if h.get('coupon_bps') and not re.search(r'(?<![\d.])' + re.escape(f'{h["coupon_bps"] / 100:.2f}') + r'(?![\d])', text):
                problems.append(f'{hid}: coupon not printed')
            if h.get('face_value_minor') and not has_amount(h['face_value_minor'], text):
                problems.append(f'{hid}: face value not printed')
            if h.get('matures_on') and not has_date(h['matures_on'], text):
                problems.append(f'{hid}: maturity date not printed')
            if h.get('maturity_year') and not re.search(r'(?<!\d)%d(?!\d)' % h['maturity_year'], text):
                problems.append(f'{hid}: maturity year not printed')
            if h.get('perpetual') and 'perp' not in text.lower():
                problems.append(f'{hid}: perpetual not printed')
            if h.get('matures_on') and h.get('perpetual'):
                problems.append(f'{hid}: perpetual with maturity')
    for p in problems:
        print(p)
    print(f'{len(problems)} problems; {sum(1 for c in ins if c["expect"])} insurance positives, '
          f'{sum(1 for c in dep if c["expect"])} FD positives, {sum(1 for c in ins + dep if not c["expect"])} negatives, '
          f'{len(cas)} CAS statements, {sum(len(s["holdings"]) for s in cas)} debt holdings')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
