#!/usr/bin/env python3
"""Self-check for test/fixtures/fresh_heldout_16 (see gen_fresh_heldout_16.py).

Every label is checked against its own mail or statement text, never
against a reader:
  * each labelled value has an evidence string that is printed in the mail
    (subject + body with HTML tags stripped and entities decoded) as a whole
    word, and parses back to exactly the label;
  * the insurer / bank is named (one of its aliases, whole word);
  * the kind, claim status, end reason and policy kind are stated by the
    mail's own words;
  * CAS: every labelled ISIN is printed and has a valid check digit, and
    its units, value, coupon and maturity are printed in its own row/block,
    and the statement date is printed in the header.
Exit code 1 on any failure.
"""

import html
import json
import re
import sys
from pathlib import Path

DIR = Path(__file__).resolve().parent.parent / 'test' / 'fixtures' / 'fresh_heldout_16'
MON = {m: i + 1 for i, m in enumerate(['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'])}
MONTH = {m: i + 1 for i, m in enumerate(['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august',
                                          'september', 'october', 'november', 'december'])}
NSDL_MON = {'JA': 1, 'FB': 2, 'MR': 3, 'AP': 4, 'MY': 5, 'JN': 6, 'JL': 7, 'AG': 8, 'SP': 9, 'OT': 10, 'NV': 11, 'DC': 12}
fails = []


def fail(cid, msg):
    fails.append(f'{cid}: {msg}')


def text_of(c):
    body = c['body']
    if '<' in body and '>' in body:
        body = re.sub(r'<br\s*/?>|</p>|</div>|</tr>|</li>|</dd>|</dt>', '\n', body, flags=re.I)
        body = re.sub(r'<[^>]+>', ' ', body)
    body = html.unescape(body)
    return c['subject'] + '\n' + body


def whole(ev, text):
    pat = r'(?<![A-Za-z0-9])(?<!\d[.,])' + re.escape(ev) + r'(?![A-Za-z0-9])(?![.,]\d)'
    return re.search(pat, text) is not None


def word_ci(w, text):
    return re.search(r'(?<![a-z0-9])' + re.escape(w.lower()) + r'(?![a-z0-9])', text.lower()) is not None


CUR = [('US$', 'USD'), ('USD', 'USD'), ('INR', 'INR'), ('Rs.', 'INR'), ('Rs', 'INR'), ('₹', 'INR'), ('AED', 'AED'),
       ('Dhs', 'AED'), ('Dh', 'AED'), ('EUR', 'EUR'), ('€', 'EUR'), ('GBP', 'GBP'), ('£', 'GBP'), ('SGD', 'SGD'),
       ('S$', 'SGD'), ('THB', 'THB')]


def parse_money(s):
    """'Rs.1,23,456/-' -> ('INR', 12345600); lakh / crore words too."""
    t = s.strip()
    cur = None
    for tok, code in CUR:
        if t.startswith(tok):
            cur, t = code, t[len(tok):].strip()
            break
        if t.endswith(' ' + tok):
            cur, t = code, t[:-len(tok) - 1].strip()
            break
    if t.endswith('/-'):
        t = t[:-2]
    m = re.fullmatch(r'(\d+(?:\.\d+)?)\s*(lakhs?|l|crore|cr)', t, flags=re.I)
    if m:
        n = float(m.group(1))
        mul = 100000 if m.group(2).lower().startswith('l') else 10000000
        return cur, int(round(n * mul * 100))
    if re.fullmatch(r'\d{1,3}(\.\d{3})+,\d{2}', t):
        t = t.replace('.', '').replace(',', '.')
    t = t.replace(',', '')
    if not re.fullmatch(r'\d+(\.\d{1,2})?', t):
        return cur, None
    whole_, _, frac = t.partition('.')
    return cur, int(whole_) * 100 + int((frac + '00')[:2])


def parse_date(s):
    t = s.strip()
    m = re.fullmatch(r'(\d{4})-(\d{2})-(\d{2})', t)
    if m:
        return f'{m.group(1)}-{m.group(2)}-{m.group(3)}'
    m = re.fullmatch(r'(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})', t)
    if m:
        return f'{m.group(3)}-{int(m.group(2)):02d}-{int(m.group(1)):02d}'
    m = re.fullmatch(r'(\d{1,2})(?:st|nd|rd|th)?[ \-]?([A-Za-z]+)[ \-]?(\d{4})', t)
    if m:
        mon = m.group(2).lower()
        mo = MONTH.get(mon) or MON.get(mon[:3])
        if mo:
            return f'{m.group(3)}-{mo:02d}-{int(m.group(1)):02d}'
    m = re.fullmatch(r'([A-Za-z]+) (\d{1,2}), (\d{4})', t)
    if m:
        mo = MONTH.get(m.group(1).lower())
        if mo:
            return f'{m.group(3)}-{mo:02d}-{int(m.group(2)):02d}'
    return None


def parse_rate(s):
    m = re.match(r'(\d+(?:\.\d+)?)', s.strip())
    return int(round(float(m.group(1)) * 100)) if m else None


KIND_CUES_INS = {
    'renewal_due': ['due', 'expire', 'expires', 'expiring', 'expiry', 'renew', 'renewal', 'lapse', 'grace', 'overdue', 'unpaid'],
    'premium_paid': ['received', 'receipt', 'paid', 'payment'],
    'policy_issued': ['issued', 'issuance', 'welcome', 'active', 'schedule', 'certificate', 'enrolled', 'policy documents'],
    'claim_update': ['claim'],
    'policy_ended': ['surrender', 'surrendered', 'cancelled', 'cancellation', 'lapsed', 'terminated', 'termination'],
}
CLAIM_CUES = {
    'submitted': ['registered', 'received', 'intimating', 'under review', 'under process'],
    'info_requested': ['documents', 'query', 'pending', 'awaited'],
    'approved': ['approved', 'authorised', 'authorisation', 'sanctioned'],
    'paid': ['settled', 'paid', 'transferred'],
    'rejected': ['repudiated', 'repudiation', 'rejected', 'declined', 'not admissible', 'cannot be admitted'],
}
END_CUES = {'surrendered': ['surrender', 'surrendered'], 'cancelled': ['cancelled', 'cancellation'],
            'lapsed': ['lapsed', 'lapse']}
PK_CUES = {
    'health': ['health', 'mediclaim', 'medical', 'critical illness'],
    'motor': ['motor', 'car', 'two wheeler', 'bike'],
    'life_term': ['term'],
    'life_savings': ['ulip', 'unit linked', 'endowment', 'savings plan', 'money back'],
    'travel': ['travel'],
    'home': ['home', 'householder'],
    'other': ['personal accident'],
}
KIND_CUES_FD = {
    'opened': ['opened', 'booked', 'booking', 'confirm', 'confirmation', 'created', 'active'],
    'renewed': ['renewed', 'renewal', 'renew', 'rolled over', 'roll over'],
    'matured': ['matured', 'maturity'],
    'closed': ['closed', 'closure', 'premature'],
}

MONEY_FIELDS = {'premium_minor', 'sum_insured_minor', 'claim_amount_minor', 'principal_minor', 'maturity_amount_minor'}
DATE_FIELDS = {'renews_on', 'start_on', 'paid_on', 'matures_on'}
SKIP = {'kind', 'kind_alt', 'insurer', 'insurer_aliases', 'bank', 'bank_aliases', 'policy_kind', 'policy_kind_alt',
        'currency', 'country', 'claim_status', 'end_reason'}


def check_cases(name, evidence, alias_key, kind_cues):
    cases = json.loads((DIR / name).read_text(encoding='utf-8'))['cases']
    ids = set()
    n_pos = n_neg = 0
    for c in cases:
        cid = c['id']
        if cid in ids:
            fail(cid, 'duplicate id')
        ids.add(cid)
        e = c['expect']
        if e is None:
            n_neg += 1
            continue
        n_pos += 1
        text = text_of(c)
        full = c['from'] + '\n' + text
        ev = {x['field']: x['printed'] for x in evidence.get(cid, [])}
        if not any(word_ci(a, full) for a in e[alias_key]):
            fail(cid, f'no alias of {e[alias_key]} in mail')
        cues = kind_cues[e['kind']] + (kind_cues.get(e.get('kind_alt'), []) if e.get('kind_alt') else [])
        if not any(word_ci(w, text) or w in text.lower() for w in cues):
            fail(cid, f'kind {e["kind"]} not stated')
        money_cur = None
        for f, v in e.items():
            if f in SKIP:
                continue
            p = ev.get(f)
            if p is None:
                fail(cid, f'{f} labelled without evidence')
                continue
            if not whole(p, text):
                fail(cid, f'{f} evidence {p!r} not printed as a whole word')
            if f in MONEY_FIELDS:
                cur, minor = parse_money(p)
                if minor != v:
                    fail(cid, f'{f} {v} but printed {p!r} parses to {minor}')
                if f in ('premium_minor', 'claim_amount_minor'):
                    money_cur = cur
                if f == 'principal_minor':
                    money_cur = money_cur or cur
            elif f in DATE_FIELDS:
                if parse_date(p) != v:
                    fail(cid, f'{f} {v} but printed {p!r} parses to {parse_date(p)}')
            elif f in ('policy_last4', 'last4'):
                tail = re.sub(r'[^A-Za-z0-9]', '', p)[-4:]
                if tail.upper() != v.upper():
                    fail(cid, f'{f} {v} but reference {p!r} ends {tail}')
            elif f == 'rate_bps':
                if parse_rate(p) != v:
                    fail(cid, f'rate {v} but printed {p!r}')
            else:
                fail(cid, f'unknown field {f}')
        if 'currency' in e and alias_key == 'insurer_aliases':
            if money_cur is not None and money_cur != e['currency']:
                fail(cid, f'currency {e["currency"]} but amount printed as {money_cur}')
            if 'premium_minor' not in e and 'claim_amount_minor' not in e:
                fail(cid, 'currency labelled with no labelled amount')
        if alias_key == 'bank_aliases':
            if e['bank'] in ('Standard Chartered', 'HSBC UAE', 'Bank of Baroda UAE') and 'country' in e:
                marks = ('AED', 'Dhs', 'Dh ', 'UAE', '.ae>', '+971', 'Dubai', 'Abu Dhabi', 'Sharjah')
                if not any(k in full for k in marks):
                    fail(cid, f'country {e["country"]} for a two-country brand with no UAE marker')
            for f in ('principal_minor', 'maturity_amount_minor'):
                if f in e:
                    cur, _ = parse_money(ev[f])
                    if cur is not None and cur != e['currency']:
                        fail(cid, f'currency {e["currency"]} but {f} printed as {cur}')
        if e.get('claim_status'):
            if not any(word_ci(w, text) for w in CLAIM_CUES[e['claim_status']]):
                fail(cid, f'claim status {e["claim_status"]} not stated')
        if e.get('end_reason'):
            if not any(word_ci(w, text) for w in END_CUES[e['end_reason']]):
                fail(cid, f'end reason {e["end_reason"]} not stated')
        if e.get('policy_kind'):
            p = ev.get('policy_kind')
            if not p or p not in text:
                fail(cid, 'policy kind labelled but its words are not printed')
            elif not any(word_ci(w, p) for w in PK_CUES[e['policy_kind']] + PK_CUES.get(e.get('policy_kind_alt') or '', [])):
                fail(cid, f'policy kind {e["policy_kind"]} not named by {p!r}')
    return n_pos, n_neg


def isin_ok(isin):
    if not re.fullmatch(r'IN[0-9A-Z]{9}[0-9]', isin):
        return False
    s = ''.join(str(int(c, 36)) for c in isin[:-1])
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return (10 - total % 10) % 10 == int(isin[-1])


def money_forms(minor):
    w, f = divmod(minor, 100)
    s = str(w)
    head, tail = s[:-3], s[-3:]
    parts = []
    while len(head) > 2:
        parts.insert(0, head[-2:])
        head = head[:-2]
    if head:
        parts.insert(0, head)
    ind = (','.join(parts) + ',' + tail) if parts else s
    return {f'{ind}.{f:02d}', f'{w:,}.{f:02d}', f'{w}.{f:02d}'}


def date_forms(iso):
    y, m, d = (int(x) for x in iso.split('-'))
    mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1]
    code = {v: k for k, v in NSDL_MON.items()}[m]
    full = list(MONTH)[m - 1].capitalize()
    return {f'{d:02d}-{mon}-{y}', f'{d:02d}/{m:02d}/{y}', f'{d:02d}-{m:02d}-{y}', f'{d:02d}{code}{y % 100:02d}',
            f'{d:02d} {mon.upper()} {y}', f'{d} {full} {y}', f'{d:02d}-{mon.upper()}-{y}', iso}


def check_cas():
    samples = json.loads((DIR / 'cas_labels.json').read_text(encoding='utf-8'))['samples']
    nh = 0
    for s in samples:
        sid = s['id']
        text = (DIR / s['file']).read_text(encoding='utf-8')
        lines = text.split('\n')
        head = '\n'.join(lines[:4])
        if not any(f in head for f in date_forms(s['statement_date'])):
            fail(sid, f'statement date {s["statement_date"]} not in header')
        dep_word = 'NSDL' if s['depository'] == 'nsdl' else 'CDSL'
        if s['depository'] == 'nsdl':
            ok = 'NSDL' in text or 'National Securities Depository' in text or 'IN30' in text
        else:
            ok = 'CDSL' in text or 'Central Depository' in text or 'BO ID' in text
        if not ok:
            fail(sid, f'depository {dep_word} not evident')
        for h in s['holdings']:
            nh += 1
            hid = f'{sid}:{h["isin"]}'
            if not isin_ok(h['isin']):
                fail(hid, 'bad ISIN check digit')
            idx = [i for i, l in enumerate(lines) if h['isin'] in l]
            if len(idx) != 1:
                fail(hid, f'ISIN printed {len(idx)} times')
                continue
            i = idx[0]
            win = '\n'.join(lines[max(0, i - 3):i + 8])
            row = lines[i]
            near = win if ('Security Name:' in win or 'ISIN:' in row) else '\n'.join(lines[max(0, i - 1):i + 2])
            if not any(whole(f, near) for f in money_forms(h['value_minor'])):
                fail(hid, f'value {h["value_minor"]} not printed near ISIN')
            u = h['units']
            if not any(whole(f, near) for f in {str(u), f'{u:,}', f'{u:.3f}', f'{u:,.3f}'}):
                fail(hid, f'units {u} not printed near ISIN')
            if 'coupon_bps' in h and h['coupon_bps'] != 0:
                if f'{h["coupon_bps"] / 100:.2f}' not in near:
                    fail(hid, f'coupon {h["coupon_bps"]} not printed')
            if h.get('coupon_bps') == 0 and not re.search(r'T-BILL|DTB|0\.00', near):
                fail(hid, 'zero coupon without T-bill wording')
            if 'matures_on' in h and not any(f in near for f in date_forms(h['matures_on'])):
                fail(hid, f'maturity {h["matures_on"]} not printed')
            if 'maturity_year' in h and str(h['maturity_year']) not in near:
                fail(hid, f'maturity year {h["maturity_year"]} not printed')
            if h.get('perpetual') and not re.search(r'PERP', near, flags=re.I):
                fail(hid, 'perpetual not stated')
            if 'face_value_minor' in h and not any(f in near for f in money_forms(h['face_value_minor'])):
                fail(hid, 'face value not printed')
    return len(samples), nh


def main():
    evidence = json.loads((DIR / 'evidence.json').read_text(encoding='utf-8'))
    ip, ineg = check_cases('insurance.json', evidence, 'insurer_aliases', KIND_CUES_INS)
    dp, dneg = check_cases('deposit.json', evidence, 'bank_aliases', KIND_CUES_FD)
    ns, nh = check_cas()
    print(f'insurance: {ip} positives, {ineg} negatives; deposits: {dp} positives, {dneg} negatives; '
          f'CAS: {ns} statements, {nh} debt holdings')
    if fails:
        print(f'{len(fails)} FAILURES')
        for f in fails:
            print('  ' + f)
        sys.exit(1)
    print('all labels supported by their own text')


if __name__ == '__main__':
    main()
