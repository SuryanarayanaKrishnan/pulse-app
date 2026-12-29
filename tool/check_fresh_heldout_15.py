#!/usr/bin/env python3
"""Self-check for test/fixtures/fresh_heldout_15 (labels against mail text).

For every labelled field of every positive it re-reads the evidence string
that the generator recorded with its own parsers (not the generator's), checks
the parsed value equals the label, and checks the evidence is printed in the
mail (raw body, subject or the HTML-to-text version) as a whole word. It also
checks that every insurer / bank alias set has at least one alias printed as
a whole word, date order (paid_on not after the mail, start before end), and
for the CAS statements that every labelled ISIN is valid and printed, and that
units, value, face value, coupon and maturity are printed near it.

Exit code 1 and a list of problems if anything is off.
"""

import datetime as dt
import html
import json
import os
import re
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..'))
DIR = os.path.join(ROOT, 'test', 'fixtures', 'fresh_heldout_15')

MONS = {m: i + 1 for i, m in enumerate(['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'])}
NSDL = {m: i + 1 for i, m in enumerate(['JA', 'FB', 'MR', 'AP', 'MY', 'JN', 'JL', 'AG', 'SP', 'OT', 'NV', 'DC'])}

problems = []


def bad(cid, msg):
    problems.append(f'{cid}: {msg}')


def html_text(s):
    if '<' not in s or '>' not in s:
        return s
    s = re.sub(r'(?is)<(style|script)[^>]*>.*?</\1>', ' ', s)
    s = re.sub(r'(?i)<br\s*/?>|</p>|</tr>|</div>|</table>', '\n', s)
    s = re.sub(r'(?i)</td>', ' ', s)
    s = re.sub(r'<!--.*?-->', ' ', s, flags=re.S)
    s = re.sub(r'<[^>]+>', '', s)
    return html.unescape(s)


def whole(hay, needle):
    i = hay.find(needle)
    while i >= 0:
        a = hay[i - 1] if i > 0 else ' '
        b = hay[i + len(needle)] if i + len(needle) < len(hay) else ' '
        if not (a.isalnum() and needle[:1].isalnum()) and not (b.isalnum() and needle[-1:].isalnum()):
            return True
        i = hay.find(needle, i + 1)
    return False


def parse_date(s):
    t = s.strip()
    t = re.sub(r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*,\s*', '', t)
    t = re.sub(r'(\d+)(st|nd|rd|th)\b', r'\1', t)
    m = re.fullmatch(r'(\d{4})-(\d{2})-(\d{2})', t)
    if m:
        return dt.date(int(m[1]), int(m[2]), int(m[3]))
    m = re.fullmatch(r'(\d{1,2})[/.-](\d{1,2})[/.-](\d{2}|\d{4})', t)
    if m:
        y = int(m[3])
        y = y + 2000 if y < 100 else y
        return dt.date(y, int(m[2]), int(m[1]))
    m = re.fullmatch(r'(\d{1,2})[ -]?([A-Za-z]{3,9})[ ,-]*(\d{2}|\d{4})', t)
    if m:
        y = int(m[3])
        y = y + 2000 if y < 100 else y
        return dt.date(y, MONS[m[2][:3].lower()], int(m[1]))
    m = re.fullmatch(r'([A-Za-z]{3,9}) (\d{1,2}), (\d{4})', t)
    if m:
        return dt.date(int(m[3]), MONS[m[1][:3].lower()], int(m[2]))
    raise ValueError(f'date? {s!r}')


_B = r'(?<![A-Za-z])'
_E = r'(?![A-Za-z])'
CUR = [(r'US\$', 'USD'), (r'S\$', 'SGD'), (r'₹', 'INR'), (_B + r'Rs' + _E, 'INR'), (_B + 'INR' + _E, 'INR'), (_B + 'AED' + _E, 'AED'),
       (_B + r'Dhs?' + _E, 'AED'), (_B + 'USD' + _E, 'USD'), (r'\$', 'USD'), (r'€', 'EUR'), (_B + 'EUR' + _E, 'EUR'), (r'£', 'GBP'),
       (_B + 'GBP' + _E, 'GBP'), (_B + 'THB' + _E, 'THB'), (_B + 'SGD' + _E, 'SGD')]


def parse_cur(s):
    for pat, c in CUR:
        if re.search(pat, s):
            return c
    return None


def parse_money(s):
    cur = parse_cur(s)
    m = re.search(r'([\d][\d.,]*)\s*(lakhs?|lacs?|crores?|cr)\b', s, re.I)
    if m:
        n = float(m[1].replace(',', ''))
        mult = 10**7 if m[2].lower().startswith('cr') else 10**5
        return round(n * mult * 100), cur
    m = re.search(r'\d[\d.,]*', s)
    num = m[0].rstrip('.,')
    if re.fullmatch(r'\d{1,3}(\.\d{3})*,\d{2}', num):
        num = num.replace('.', '').replace(',', '.')
    else:
        num = num.replace(',', '')
    return round(float(num) * 100), cur


PK = [('life_term', r'\bterm\b'), ('life_savings', r'endowment|ulip|unit[ -]linked|savings|money back'),
      ('travel', r'travel|trip'), ('home', r'home|householder|griha|contents|building'),
      ('motor', r'car\b|motor|bike|two[ -]wheeler|vehicle|four wheeler'),
      ('health', r'health|medical|mediclaim|critical illness|personal accident|\bgmc\b')]
CS = [('info_requested', r'document|query|deficiency|pending'), ('rejected', r'reject|repudiat|declin|not admissible'),
      ('paid', r'paid|settled|credited|transferred|reimbursed|on its way'), ('approved', r'approv|sanction|authoris|authoriz'),
      ('submitted', r'registered|received|intimated|submitted')]
ER = [('cancelled', r'cancel'), ('surrendered', r'surrender'), ('lapsed', r'lapse')]


def classify(table, s):
    for k, pat in table:
        if re.search(pat, s, re.I):
            return k
    return None


INS_KEYS = {'kind', 'kind_alt', 'insurer', 'insurer_aliases', 'policy_kind', 'policy_kind_alt', 'renews_on', 'start_on', 'paid_on',
            'premium_minor', 'currency', 'sum_insured_minor', 'policy_last4', 'claim_status', 'claim_amount_minor', 'end_reason'}
DEP_KEYS = {'kind', 'kind_alt', 'bank', 'bank_aliases', 'country', 'currency', 'principal_minor', 'rate_bps', 'start_on',
            'matures_on', 'maturity_amount_minor', 'last4'}
NO_EV = {'kind', 'kind_alt', 'insurer_aliases', 'bank_aliases', 'country', 'policy_kind_alt'}


def check_case(c, ev, keys, name_key):
    cid = c['id']
    e = c['expect']
    hay_raw = c['subject'] + '\n' + c['body']
    hay_txt = c['subject'] + '\n' + html_text(c['body'])
    for k in e:
        if k not in keys:
            bad(cid, f'unknown key {k}')
    for k, v in e.items():
        if k in NO_EV:
            continue
        s = ev.get(k)
        if s is None:
            bad(cid, f'no evidence for {k}')
            continue
        if k not in ('policy_kind',) and not (whole(hay_raw, s) or whole(hay_txt, s)):
            bad(cid, f'evidence for {k} not printed as a whole word: {s!r}')
        try:
            if k.endswith('_minor'):
                got, cur = parse_money(s)
                if got != v:
                    bad(cid, f'{k}: evidence {s!r} reads {got}, label {v}')
            elif k == 'currency':
                got = parse_cur(s)
                if got != v:
                    bad(cid, f'currency: evidence {s!r} reads {got}, label {v}')
            elif k in ('renews_on', 'start_on', 'paid_on', 'matures_on'):
                got = parse_date(s).isoformat()
                if got != v:
                    bad(cid, f'{k}: evidence {s!r} reads {got}, label {v}')
            elif k in ('policy_last4', 'last4'):
                got = re.sub(r'[^A-Za-z0-9]', '', s)[-4:]
                if got != v:
                    bad(cid, f'{k}: evidence {s!r} gives {got}, label {v}')
            elif k == 'rate_bps':
                got = round(float(re.search(r'\d+(\.\d+)?', s)[0]) * 100)
                if got != v:
                    bad(cid, f'rate: {s!r} -> {got} vs {v}')
            elif k == 'policy_kind':
                if not re.search(r'(?i)(^|[^a-z0-9])' + re.escape(s) + r'($|[^a-z0-9])', hay_txt):
                    bad(cid, f'policy kind phrase {s!r} not printed')
                got = classify(PK, s)
                if got != v:
                    bad(cid, f'policy_kind phrase {s!r} reads {got}, label {v}')
            elif k == 'claim_status':
                got = classify(CS, s)
                if got != v:
                    bad(cid, f'claim_status phrase {s!r} reads {got}, label {v}')
            elif k == 'end_reason':
                got = classify(ER, s)
                if got != v:
                    bad(cid, f'end_reason phrase {s!r} reads {got}, label {v}')
            elif k in ('insurer', 'bank'):
                pass
        except Exception as ex:  # noqa
            bad(cid, f'{k}: cannot parse {s!r}: {ex}')
    aliases = e[name_key + '_aliases']
    low = hay_txt.lower()
    if not any(re.search(r'(^|[^a-z0-9])' + re.escape(a) + r'($|[^a-z0-9])', low) for a in aliases):
        bad(cid, f'no {name_key} alias printed: {aliases}')
    rd = dt.date.fromisoformat(c['received_at'][:10])
    if 'paid_on' in e and dt.date.fromisoformat(e['paid_on']) > rd:
        bad(cid, 'paid_on after the mail arrived')
    if 'start_on' in e:
        end = e.get('renews_on') or e.get('matures_on')
        if end and dt.date.fromisoformat(end) <= dt.date.fromisoformat(e['start_on']):
            bad(cid, 'end date not after start date')
    for a, b in (('premium_minor', 'sum_insured_minor'), ('principal_minor', 'maturity_amount_minor')):
        if a in e and b in e and e[a] == e[b]:
            bad(cid, f'{a} equals {b}')


def isin_ok(isin):
    if not re.fullmatch(r'[A-Z]{2}[A-Z0-9]{9}\d', isin):
        return False
    digits = ''.join(str(int(ch, 36)) for ch in isin[:11])
    total = 0
    for i, ch in enumerate(reversed(digits)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            d = d - 9 if d > 9 else d
        total += d
    return (10 - total % 10) % 10 == int(isin[11])


def name_facts(name):
    f = {}
    m = re.search(r'(?<![\d.])(\d{1,2}\.\d{2})(?![\d])', name)
    if m:
        f['coupon_bps'] = round(float(m[1]) * 100)
    m = (re.search(r'(\d{2})-([A-Z]{3})-(\d{4})', name) or re.search(r'(\d{2})\.(\d{2})\.(\d{4})', name)
         or re.search(r'\b(\d{2})([A-Z]{3})(\d{2})\b', name) or re.search(r'\b(\d{2})([A-Z]{2})(\d{2})\b', name))
    if m:
        a, b, c = m.groups()
        mon = int(b) if b.isdigit() else (MONS.get(b.lower()) if len(b) == 3 else NSDL[b])
        y = int(c) + 2000 if len(c) == 2 else int(c)
        f['matures_on'] = dt.date(y, mon, int(a)).isoformat()
    else:
        ys = [y for y in re.findall(r'(?<![\d-])(20\d\d)(?![\d-])', name)]
        if ys:
            f['maturity_year'] = int(ys[-1])
    if 'PERP' in name:
        f['perpetual'] = True
    return f


def money_forms(minor):
    whole_, frac = divmod(minor, 100)
    s = str(whole_)
    head, tail = s[:-3], s[-3:]
    parts = []
    while len(head) > 2:
        parts.insert(0, head[-2:])
        head = head[:-2]
    if head:
        parts.insert(0, head)
    ind = (','.join(parts) + ',' + tail) if parts else tail
    return {f'{ind}.{frac:02d}', f'{whole_:,}.{frac:02d}'}


def check_cas(ev):
    lab = json.load(open(os.path.join(DIR, 'cas_labels.json'), encoding='utf-8'))
    for s in lab['samples']:
        text = open(os.path.join(DIR, s['file']), encoding='utf-8').read()
        sid = s['id']
        isins = [m.start() for m in re.finditer(r'\bIN[A-Z0-9]{10}\b', text)]
        for h in s['holdings']:
            i = text.find(h['isin'])
            if i < 0 or not isin_ok(h['isin']):
                bad(sid, f'ISIN {h["isin"]} missing or invalid')
                continue
            ls = text.rfind('\n', 0, i) + 1
            nxt = [x for x in isins if x > i]
            end = nxt[0] if nxt else len(text)
            win = text[ls:end]
            if not any(whole(win, f) for f in money_forms(h['value_minor'])):
                bad(sid, f'{h["isin"]}: value {h["value_minor"]} not printed near ISIN')
            if not re.search(r'(?<![\d.,])' + re.escape(str(h['units'])) + r'(\.0+)?(?![\d,])', win):
                bad(sid, f'{h["isin"]}: units {h["units"]} not printed near ISIN')
            if 'face_value_minor' in h and not any(whole(win, f) for f in money_forms(h['face_value_minor'])):
                bad(sid, f'{h["isin"]}: face value not printed')
            name = ev[sid][h['isin']]
            for tok in name.split():
                if not whole(win, tok):
                    bad(sid, f'{h["isin"]}: name word {tok!r} not printed near ISIN')
            facts = name_facts(name)
            for k in ('coupon_bps', 'matures_on', 'maturity_year', 'perpetual'):
                if k in h and facts.get(k) != h[k]:
                    bad(sid, f'{h["isin"]}: {k} label {h[k]} but text gives {facts.get(k)}')
                if k not in h and k in facts and not (k == 'maturity_year' and 'matures_on' in h):
                    bad(sid, f'{h["isin"]}: text prints {k}={facts[k]} but no label')
        # statement date printed
        d = dt.date.fromisoformat(s['statement_date'])
        forms = [d.strftime('%d-%b-%Y'), d.strftime('%d-%m-%Y'), d.strftime('%d/%m/%Y'), f'{d.day} {d.strftime("%B")} {d.year}']
        if not any(f in text for f in forms):
            bad(sid, 'statement date not printed')


def main():
    ev = json.load(open(os.path.join(DIR, 'evidence.json'), encoding='utf-8'))
    n = 0
    for fname, keys, nk in (('insurance.json', INS_KEYS, 'insurer'), ('deposit.json', DEP_KEYS, 'bank')):
        for c in json.load(open(os.path.join(DIR, fname), encoding='utf-8'))['cases']:
            if c['expect'] is None:
                continue
            n += 1
            check_case(c, ev.get(c['id'], {}), keys, nk)
    check_cas(ev)
    if problems:
        print('\n'.join(problems))
        print(f'{len(problems)} problems')
        sys.exit(1)
    print(f'ok: {n} labelled mails and 20 statements checked')


if __name__ == '__main__':
    main()
