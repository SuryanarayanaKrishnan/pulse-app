#!/usr/bin/env python3
"""Fourth fresh held-out batch (Dec 24 2026) for three readers:

  * detectInsuranceMail  (lib/core/engine/insurance_mail.dart)
  * detectDepositAdvice  (lib/core/engine/deposit_mail.dart)
  * parseDepositoryCas   (lib/core/engine/depository_cas.dart)

Written from scratch without reading the readers, their tests, the batch 3
generator or any held-out fixture. Looked at for the call API and label
schema only: the batch 3 harness, the enum names in lib/data/
insurance_models.dart and test/accuracy/*_mail_test.dart, and the label
helpers and CAS security names of tool/gen_fresh_heldout_2026_12b.py (an
older batch; its wording and layouts were not reused).

Everything is SYNTHETIC: people, policy, claim, member, deposit and account
numbers, ISINs and issuer names are made up. Insurer and bank brand names and
their public web domains are used only as senders and letterheads.

Labels ("expect") list only what the final mail text shows: every labelled
value is checked against the rendered body (its printed form must be in the
text) and dropped when the layout did not print it. A missing key is not
scored. Dates are ISO yyyy-mm-dd, money is integer minor units.

Output: test/fixtures/fresh_heldout_4/{insurance.json,deposit.json,
cas_labels.json} and test/fixtures/fresh_heldout_4/cas/*.txt
"""

import datetime as dt
import json
import os
import random
import re
import string

SEED = 20261224  # new seed, differs from every earlier generator
R = random.Random(SEED)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'test',
                    'fixtures', 'fresh_heldout_4')

MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
          'August', 'September', 'October', 'November', 'December']
MON3 = [m[:3] for m in MONTHS]
DAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday',
        'Sunday']

# ---------------------------------------------------------------- helpers


def iso(d):
    return d.isoformat()


def plus(d, n):
    return d + dt.timedelta(days=n)


def plus_months(d, n):
    m = d.month - 1 + n
    y = d.year + m // 12
    m = m % 12 + 1
    last = [31, 29 if y % 4 == 0 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30,
            31][m - 1]
    return dt.date(y, m, min(d.day, last))


def ordinal(n):
    if 10 <= n % 100 <= 20:
        return '%dth' % n
    return '%d%s' % (n, {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th'))


DATE_STYLES = ['dmy/', 'dmy-', 'dmy.', 'd-Mon-y', 'd Mon y', 'd Month y',
               'Month d, y', 'dth Mon y', 'iso', 'dMONy', 'Day, d Month y',
               'd-MON-y', 'dd Mon, y']


def fd(d, style=None):
    s = style or R.choice(DATE_STYLES)
    return {
        'dmy/': '%02d/%02d/%d' % (d.day, d.month, d.year),
        'dmy-': '%02d-%02d-%d' % (d.day, d.month, d.year),
        'dmy.': '%02d.%02d.%d' % (d.day, d.month, d.year),
        'd-Mon-y': '%02d-%s-%d' % (d.day, MON3[d.month - 1], d.year),
        'd-MON-y': '%02d-%s-%d' % (d.day, MON3[d.month - 1].upper(), d.year),
        'd Mon y': '%d %s %d' % (d.day, MON3[d.month - 1], d.year),
        'd Month y': '%d %s %d' % (d.day, MONTHS[d.month - 1], d.year),
        'Month d, y': '%s %d, %d' % (MONTHS[d.month - 1], d.day, d.year),
        'dth Mon y': '%s %s %d' % (ordinal(d.day), MON3[d.month - 1], d.year),
        'iso': d.isoformat(),
        'dMONy': '%02d%s%d' % (d.day, MON3[d.month - 1].upper(), d.year),
        'Day, d Month y': '%s, %d %s %d' % (DAYS[d.weekday()], d.day,
                                             MONTHS[d.month - 1], d.year),
        'dd Mon, y': '%02d %s, %d' % (d.day, MON3[d.month - 1], d.year),
    }[s]


def rdate(lo=dt.date(2026, 11, 2), span=110):
    return plus(lo, R.randrange(span))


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


def group_w(n):
    return '{:,}'.format(n)


def amt(minor, grouping='w', dec=True):
    whole, frac = divmod(minor, 100)
    g = group_in(whole) if grouping == 'in' else group_w(whole)
    if not dec and frac == 0:
        return g
    return '%s.%02d' % (g, frac)


def money(minor, cur, style=None):
    if cur == 'AED':
        s = style if style is not None else R.randrange(8)
        return ['AED %s' % amt(minor), 'AED%s' % amt(minor),
                'Dhs. %s' % amt(minor), '%s AED' % amt(minor),
                'AED %s' % amt(minor), 'Dh %s' % amt(minor),
                'AED %s' % amt(minor, dec=False) if minor % 100 == 0 else
                'AED %s' % amt(minor), 'UAE Dirham %s' % amt(minor)][s]
    if cur == 'INR':
        s = style if style is not None else R.randrange(8)
        return ['Rs. %s' % amt(minor, 'in'), 'Rs %s' % amt(minor, 'in'),
                '₹%s' % amt(minor, 'in'), '₹ %s' % amt(minor, 'in'),
                'INR %s' % amt(minor, 'in'),
                'INR %s' % amt(minor, 'w'),
                '₹%s' % amt(minor, 'in', dec=False) if minor % 100 == 0 else
                '₹%s' % amt(minor, 'in'), '%s INR' % amt(minor, 'in')][s]
    if cur == 'USD':
        return R.choice(['USD %s' % amt(minor), 'US$ %s' % amt(minor),
                         'USD%s' % amt(minor)])
    if cur == 'SAR':
        return 'SAR %s' % amt(minor)
    raise ValueError(cur)


def lakh_words(minor):
    rupees = minor // 100
    if rupees >= 10000000 and rupees % 10000000 == 0:
        n = rupees // 10000000
        return R.choice(['₹%d Crore' % n, 'Rs. %d crore' % n,
                         'INR %d Cr' % n])
    n = rupees // 100000
    return R.choice(['₹%d Lakh' % n, 'Rs. %d lakhs' % n, 'Rs %d Lacs' % n,
                     '₹ %d lakh' % n])


def digits(n):
    return ''.join(R.choice(string.digits) for _ in range(n))


def last4(ref):
    clean = re.sub(r'[^A-Za-z0-9]', '', ref)
    return clean[-4:].upper()


def masked(ref, ch='X'):
    clean = re.sub(r'[^A-Za-z0-9]', '', ref)
    return ch * (len(clean) - 4) + clean[-4:]


PEOPLE = ['Kiran Rao', 'Meera Pillai', 'Arjun Nair', 'Fatima Al Zarooni',
          'Omar Haddad', 'Priya Venkatesh', 'Rahul Bhatia', 'Sneha Kulkarni',
          'Vikram Sethi', 'Aisha Rahman', 'Daniel Mathew', 'Lakshmi Iyer',
          'Nikhil Joshi', 'Sara Qureshi', 'Tariq Mansoor', 'Ananya Ghosh',
          'Rohit Menon', 'Divya Krishnan', 'Hassan Al Marri', 'Neha Saxena']


def person():
    return R.choice(PEOPLE)


def user_addr(p):
    first, last = p.split(' ', 1)
    return '%s.%s.test@%s' % (first.lower(), last.split()[-1].lower(),
                              R.choice(['gmail.com', 'outlook.com',
                                        'yahoo.com']))


# ---------------------------------------------------------------- insurers

def ins(name, aliases, domain, country, lines, takaful=False, display=None,
        tel=None):
    return dict(name=name, aliases=aliases, domain=domain, country=country,
                lines=lines, takaful=takaful, display=display or name,
                tel=tel)


H, T, S, CI, TOP, GRP = 'health', 'term', 'savings', 'ci', 'topup', 'group'

INSURERS = [
    # UAE
    ins('Daman', ['daman', 'national health insurance'], 'damanhealth.ae',
        'AE', [H, GRP], display='Daman National Health Insurance'),
    ins('Orient Insurance', ['orient'], 'orientinsurance.com', 'AE',
        [H, GRP, CI]),
    ins('ADNIC', ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'AE',
        [H, GRP], display='Abu Dhabi National Insurance Company'),
    ins('Salama', ['salama', 'islamic arab insurance'], 'salama.ae', 'AE',
        [H, T, S], takaful=True, display='Salama Islamic Arab Insurance'),
    ins('Watania Takaful', ['watania'], 'watania.ae', 'AE', [H, T],
        takaful=True),
    ins('Takaful Emarat', ['takaful emarat'], 'takafulemarat.com', 'AE',
        [H, T, CI], takaful=True),
    ins('Abu Dhabi National Takaful', ['abu dhabi national takaful',
                                       'adnt'], 'takaful.ae', 'AE', [H, T],
        takaful=True),
    ins('MetLife', ['metlife'], 'metlife.ae', 'AE', [T, S, CI],
        display='MetLife Gulf'),
    ins('Zurich International Life', ['zurich'], 'zurich.ae', 'AE', [T, S]),
    ins('Cigna', ['cigna'], 'cigna.ae', 'AE', [H],
        display='Cigna Insurance Middle East'),
    ins('Bupa Global', ['bupa'], 'bupaglobal.com', 'AE', [H]),
    ins('Allianz Care', ['allianz'], 'allianzcare.com', 'AE', [H]),
    ins('Now Health International', ['now health'], 'now-health.com', 'AE',
        [H]),
    ins('Dubai Insurance', ['dubai insurance'], 'dubins.ae', 'AE', [H, GRP],
        display='Dubai Insurance Company'),
    ins('Al Buhaira National Insurance', ['al buhaira', 'buhaira'],
        'albuhaira.com', 'AE', [H]),
    ins('RAK Insurance', ['rak insurance', 'rakinsurance'],
        'rakinsurance.com', 'AE', [H, GRP]),
    ins('Union Insurance', ['union insurance'], 'unioninsuranceuae.com',
        'AE', [H, T]),
    ins('Liva Insurance', ['liva'], 'livainsurance.ae', 'AE', [H]),
    ins('Fidelity United', ['fidelity united'], 'fidelityunited.ae', 'AE',
        [H, T]),
    ins('National General Insurance', ['national general', 'ngi'],
        'ngi.ae', 'AE', [H, GRP]),
    ins('Methaq Takaful', ['methaq'], 'methaq.ae', 'AE', [H],
        takaful=True),
    ins('Sukoon Takaful', ['sukoon takaful', 'sukoon'], 'sukoontakaful.com',
        'AE', [H, T], takaful=True),
    ins('Emirates Insurance', ['emirates insurance'], 'eminsco.com', 'AE',
        [H, GRP]),
    # India
    ins('Star Health', ['star health'], 'starhealth.in', 'IN', [H, TOP, CI],
        display='Star Health and Allied Insurance'),
    ins('Niva Bupa', ['niva bupa', 'niva'], 'nivabupa.com', 'IN',
        [H, TOP, CI]),
    ins('Care Health', ['care health', 'care insurance'],
        'careinsurance.com', 'IN', [H, TOP, CI],
        display='Care Health Insurance'),
    ins('ManipalCigna', ['manipalcigna', 'manipal cigna'],
        'manipalcigna.com', 'IN', [H, TOP]),
    ins('Aditya Birla Health', ['aditya birla health', 'aditya birla'],
        'adityabirlacapital.com', 'IN', [H, CI],
        display='Aditya Birla Health Insurance'),
    ins('ICICI Lombard', ['icici lombard'], 'icicilombard.com', 'IN',
        [H, TOP, GRP]),
    ins('Bajaj General', ['bajaj general', 'bajaj allianz general',
                          'bajaj allianz'], 'bajajallianz.co.in', 'IN',
        [H, TOP], display='Bajaj General Insurance'),
    ins('Tata AIG', ['tata aig'], 'tataaig.com', 'IN', [H, GRP]),
    ins('SBI General', ['sbi general'], 'sbigeneral.in', 'IN', [H, TOP]),
    ins('New India Assurance', ['new india'], 'newindia.co.in', 'IN',
        [H, GRP]),
    ins('United India Insurance', ['united india'], 'uiic.co.in', 'IN', [H]),
    ins('Oriental Insurance', ['oriental insurance', 'oriental'],
        'orientalinsurance.org.in', 'IN', [H]),
    ins('Go Digit', ['digit', 'go digit'], 'godigit.com', 'IN', [H, TOP],
        display='Go Digit General Insurance'),
    ins('Acko', ['acko'], 'acko.com', 'IN', [H, GRP],
        display='Acko General Insurance'),
    ins('Royal Sundaram', ['royal sundaram'], 'royalsundaram.in', 'IN', [H]),
    ins('Future Generali', ['future generali', 'generali'],
        'futuregenerali.in', 'IN', [H, CI]),
    ins('IFFCO Tokio', ['iffco tokio', 'iffco-tokio'], 'iffcotokio.co.in',
        'IN', [H]),
    ins('Galaxy Health', ['galaxy health', 'galaxy'], 'galaxyhealth.com',
        'IN', [H, TOP], display='Galaxy Health Insurance'),
    ins('LIC', ['lic', 'life insurance corporation'], 'licindia.in', 'IN',
        [T, S], display='Life Insurance Corporation of India'),
    ins('HDFC Life', ['hdfc life'], 'hdfclife.com', 'IN', [T, S]),
    ins('ICICI Prudential Life', ['icici prudential', 'icici pru'],
        'iciciprulife.com', 'IN', [T, S]),
    ins('SBI Life', ['sbi life'], 'sbilife.co.in', 'IN', [T, S]),
    ins('Axis Max Life', ['axis max life', 'max life'], 'axismaxlife.com',
        'IN', [T, S]),
    ins('Tata AIA', ['tata aia'], 'tataaia.com', 'IN', [T, S]),
    ins('Bajaj Allianz Life', ['bajaj allianz life', 'bajaj life'],
        'bajajallianzlife.com', 'IN', [T, S]),
    ins('Kotak Life', ['kotak life', 'kotak mahindra life'],
        'kotaklife.com', 'IN', [T, S]),
    ins('PNB MetLife', ['pnb metlife'], 'pnbmetlife.com', 'IN', [T, S]),
    ins('Canara HSBC Life', ['canara hsbc'], 'canarahsbclife.com', 'IN',
        [T, S]),
    ins('Bandhan Life', ['bandhan life', 'bandhan'], 'bandhanlife.com', 'IN',
        [T]),
    ins('Star Union Dai-ichi Life', ['star union dai-ichi', 'sud life'],
        'sudlife.in', 'IN', [S]),
    ins('IndiaFirst Life', ['indiafirst'], 'indiafirstlife.com', 'IN', [T, S]),
    ins('Ageas Federal Life', ['ageas federal', 'ageas'],
        'ageasfederal.com', 'IN', [T, S]),
    ins('Pramerica Life', ['pramerica'], 'pramericalife.in', 'IN', [T]),
    ins('Edelweiss Life', ['edelweiss'], 'edelweisslife.in', 'IN', [T, S]),
    ins('Shriram Life', ['shriram life', 'shriram'], 'shriramlife.com', 'IN',
        [S]),
]

# Wording per line: (words, policy_kind label or None)
LINE_WORDS = {
    H: [('Health Insurance', 'health'), ('Medical Insurance', 'health'),
        ('Family Floater Health Policy', 'health'),
        ('Individual Health Plan', 'health'),
        ('Comprehensive Medical Plan', 'health'),
        ('Mediclaim Policy', 'health'),
        ('Health Takaful', 'health')],
    TOP: [('Super Top-up Health Policy', 'health'),
          ('Health Top Up Plan', 'health'),
          ('Super Top Up Health Insurance', 'health')],
    GRP: [('Group Medical Insurance', 'health'),
          ('Group Health Cover', 'health'),
          ('Corporate Group Health Policy', 'health')],
    CI: [('Critical Illness Cover', None), ('Critical Illness Plan', None),
         ('Cancer and Heart Care Plan', None)],
    T: [('Term Life Plan', 'life_term'), ('Term Insurance', 'life_term'),
        ('Pure Term Protection Plan', 'life_term'),
        ('Family Takaful Term Plan', 'life_term'),
        ('iSecure Life', None), ('Protect Plus', None)],
    S: [('Endowment Savings Plan', 'life_savings'),
        ('Unit Linked Savings Plan', 'life_savings'),
        ('Guaranteed Savings Plan', 'life_savings'),
        ('Money Back Savings Plan', 'life_savings'),
        ('Savings Takaful Plan', 'life_savings'),
        ('Wealth Maximiser', None), ('Jeevan Utsav', None),
        ('Smart Future Builder', None)],
}


def plan_for(i, line):
    opts = LINE_WORDS[line]
    if not i['takaful']:
        opts = [o for o in opts if 'Takaful' not in o[0]]
    if i['country'] == 'AE':
        opts = [o for o in opts if o[0] not in ('Mediclaim Policy',
                                                'Jeevan Utsav')]
    return R.choice(opts)


def policy_ref(i, line):
    c = i['country']
    f = R.randrange(7)
    if c == 'AE':
        return [
            'DXB/%s/2026/%s' % (R.choice(['MED', 'HLT', 'LIF', 'TKF']),
                                digits(6)),
            'P%s' % digits(9),
            '%s-%s-%s' % (R.choice(['AUH', 'DXB', 'SHJ']), digits(4),
                          digits(6)),
            'POL%s' % digits(8),
            '%s/%s/%s' % (digits(2), digits(4), digits(7)),
            'MB%s' % digits(7),
            'TK-%s-%s' % (digits(3), digits(5)),
        ][f]
    if line in (T, S):
        return [digits(9), digits(8), 'C%s' % digits(9), '0%s' % digits(9),
                digits(10), '%s%s' % (R.choice(['UL', 'TP', 'EN']),
                                      digits(8)), digits(9)][f]
    return [
        '%s/%s/%s/%s' % (digits(4), digits(8), digits(2), digits(3)),
        'P/%s/01/2027/%s' % (digits(6), digits(6)),
        '%s%s' % (digits(2), digits(10)),
        'OG-27-%s-%s-%s' % (digits(4), digits(4), digits(8)),
        '%s' % digits(14),
        'H%s' % digits(9),
        '%s-%s' % (digits(5), digits(7)),
    ][f]


def sender(i):
    local = R.choice(['noreply', 'customercare', 'renewals', 'policy',
                      'service', 'claims', 'donotreply', 'care', 'alerts'])
    sub = R.choice(['', '', 'mail.', 'email.', 'comms.'])
    return '%s <%s@%s%s>' % (i['display'], local, sub, i['domain'])


def tel(i):
    if i['country'] == 'AE':
        return R.choice(['800 %s' % digits(4), '800-%s' % digits(5),
                         '+971 4 %s %s' % (digits(3), digits(4)),
                         '600 5%s' % digits(5)])
    return R.choice(['1800-%s-%s' % (digits(3), digits(4)),
                     '1800 %s %s' % (digits(3), digits(4)),
                     '022-%s' % digits(8), '+91 %s %s' % (digits(5),
                                                         digits(5))])


def signature(i, rich):
    c = i['country']
    lines = ['Regards,', R.choice(['Customer Care Team', 'Policy Servicing',
                                   'Claims Department', 'Renewals Desk',
                                   'Member Services']), i['display']]
    if rich:
        if c == 'AE':
            lines += [
                'Toll free %s | WhatsApp +971 5%s %s' % (tel(i), digits(1),
                                                       digits(7)),
                'P.O. Box %s, %s, United Arab Emirates' % (
                    digits(R.choice([4, 5, 6])),
                    R.choice(['Dubai', 'Abu Dhabi', 'Sharjah'])),
                R.choice(['Registered under Federal Law No. 6 of 2007, '
                          'Registration No. %s' % digits(2),
                          'TRN 100%s00003' % digits(9),
                          'Licensed by the Central Bank of the UAE, '
                          'License No. %s' % digits(3)]),
            ]
        else:
            lines += [
                'Toll free: %s (%s)' % (tel(i), R.choice(['9 AM to 9 PM',
                                                         '24x7'])),
                'IRDAI Registration No. %s' % digits(3),
                'CIN: U66%s%s%dPLC%s' % (digits(3), R.choice(['MH', 'TN',
                                                               'DL', 'KA']),
                                          R.choice([2000, 2006, 2012]),
                                          digits(6)),
                R.choice(['UIN: %s%s%s' % (digits(3), R.choice(['L', 'N']),
                                           digits(3)) + 'V0%d' % R.choice(
                                               [1, 2, 3]),
                          'Trade Logo displayed belongs to the respective '
                          'owners and is used under licence.',
                          'Beware of spurious phone calls and fictitious '
                          'offers.']),
            ]
    return lines


GREETINGS = ['Dear {p},', 'Dear Mr./Ms. {p},', 'Dear Policyholder,',
             'Dear Customer,', 'Hi {f},', 'Dear Valued Member,',
             'Hello {f},', 'Dear Sir/Madam,', 'Dear {p}']


def greeting(p):
    return R.choice(GREETINGS).format(p=p, f=p.split()[0])


ARABIC_FIRST = ['عزيزي العميل،', 'تحية طيبة وبعد،', 'عميلنا العزيز،',
                'السلام عليكم،']
HINDI_FIRST = ['प्रिय ग्राहक,', 'नमस्ते,', 'प्रिय पॉलिसीधारक,']


# ---------------------------------------------------------------- render

def strip_html(h):
    t = re.sub(r'</t[dh]>\s*<t[dh][^>]*>', ' : ', h)
    t = re.sub(r'<br\s*/?>|</p>|</tr>|</div>', '\n', t)
    t = re.sub(r'<[^>]+>', '', t)
    return re.sub(r'\n{3,}', '\n\n', t).strip()


def render(layout, p, intro, facts, outro, sig, prose=None, oneliner=None,
           rng_sep=None):
    """Lays out a mail body. facts: list of (label, value)."""
    g = greeting(p)
    if layout == 'oneliner':
        return oneliner
    if layout == 'prose':
        return '\n\n'.join([g, prose, outro, '\n'.join(sig)])
    if layout == 'text_kv':
        sep = rng_sep or R.choice([' : ', ': ', ' - ', '\t', ' :- ', ' = '])
        rows = ['%s%s%s' % (k, sep, v) for k, v in facts]
        return '\n\n'.join([g, intro, '\n'.join(rows), outro,
                            '\n'.join(sig)])
    if layout == 'text_header':
        heads = [k for k, _ in facts]
        vals = [v for _, v in facts]
        w = [max(len(a), len(b)) + R.choice([2, 3, 4]) for a, b in
             zip(heads, vals)]
        hl = ''.join(h.ljust(x) for h, x in zip(heads, w)).rstrip()
        vl = ''.join(v.ljust(x) for v, x in zip(vals, w)).rstrip()
        rule = '-' * len(hl) if R.random() < .5 else None
        table = '\n'.join([hl] + ([rule] if rule else []) + [vl])
        return '\n\n'.join([g, intro, table, outro, '\n'.join(sig)])
    if layout == 'html_kv':
        style = R.choice(['', ' style="border-collapse:collapse"',
                          ' border="1" cellpadding="4"'])
        rows = ''.join(
            '<tr><td%s>%s</td><td>%s</td></tr>' % (
                R.choice(['', ' style="font-weight:bold"', ' width="40%"']),
                k, v) for k, v in facts)
        return ('<html><body><p>%s</p><p>%s</p><table%s>%s</table>'
                '<p>%s</p><p>%s</p></body></html>' % (
                    g, intro, style, rows, outro, '<br>'.join(sig)))
    if layout == 'html_header':
        hr = ''.join('<th>%s</th>' % k for k, _ in facts)
        vr = ''.join('<td>%s</td>' % v for _, v in facts)
        return ('<html><body><div>%s</div><div>%s</div><br>'
                '<table border="1"><thead><tr>%s</tr></thead><tbody>'
                '<tr>%s</tr></tbody></table><div>%s</div><br><div>%s</div>'
                '</body></html>' % (g, intro, hr, vr, outro,
                                    '<br>'.join(sig)))
    raise ValueError(layout)


def first_line(body, line):
    if body.startswith('<html>'):
        return body.replace('<body>', '<body><p>%s</p>' % line, 1)
    return line + '\n' + body


def forward(orig_from, subj, sent, body, p):
    me = '%s <%s>' % (p, user_addr(p))
    note = R.choice(['FYI', 'Please add this to Pulse.', 'Sharing for our '
                     'records.', '', 'see below', 'Forwarding as discussed.'])
    hdr = ['---------- Forwarded message ---------', 'From: %s' % orig_from,
           'Date: %s' % sent, 'Subject: %s' % subj, 'To: %s' % me]
    if R.random() < .4:
        hdr = ['-----Original Message-----', 'From: %s' % orig_from,
               'Sent: %s' % sent, 'To: %s' % me, 'Subject: %s' % subj]
    if body.startswith('<html>'):
        inner = body[len('<html><body>'):-len('</body></html>')]
        out = ('<html><body><div>%s</div><br><div>%s</div><br>%s'
               '</body></html>' % (note, '<br>'.join(hdr), inner))
    else:
        out = '%s\n\n%s\n\n%s' % (note, '\n'.join(hdr), body)
    return me, R.choice(['Fwd: ', 'FW: ', 'Fw: ']) + subj, out


def quoted(orig_from, subj, sent, body, p):
    me = '%s <%s>' % (p, user_addr(p))
    text = strip_html(body) if body.startswith('<html>') else body
    reply = R.choice(['Thanks, noted. Will pay before the date.',
                      'Received, thank you.', 'Ok thanks',
                      'Can you share the invoice as PDF as well?',
                      'Noted with thanks.\n\nSent from my iPhone'])
    q = '\n'.join('> ' + ln if ln else '>' for ln in text.split('\n'))
    out = '%s\n\nOn %s, %s wrote:\n%s' % (reply, sent, orig_from, q)
    return me, R.choice(['Re: ', 'RE: ']) + subj, out


def insurer_reply(body, p, trap):
    """Insurer answers a customer's question; the question is quoted below."""
    q = R.choice([
        'Hi team, my card ending %s was charged twice last year, please '
        'check before you debit again.' % trap,
        'Hello, can you confirm my renewal? My old member number was %s.'
        % trap,
        'Dear sir, please update my mobile number to 05%s %s.' % (
            digits(1), digits(7)),
    ])
    quote = '\n\n-----Original Message-----\nFrom: %s\nSent: %s\n' \
            'Subject: Query on my policy\n\n%s' % (p, fd(rdate(), 'Day, d '
                                                        'Month y'), q)
    if body.startswith('<html>'):
        return body.replace('</body>', '<pre>%s</pre></body>' % quote)
    return body + quote


# ---------------------------------------------------------------- insurance

def pick_cur(i):
    if i['country'] == 'IN':
        return 'INR'
    if i['name'] in ('Bupa Global', 'Allianz Care', 'Now Health '
                     'International') and R.random() < .5:
        return 'USD'
    return 'AED'


def premium_for(line, cur, monthly=False):
    if cur == 'INR':
        lo, hi = {H: (8000, 62000), TOP: (2500, 14000), GRP: (4000, 18000),
                  CI: (3000, 20000), T: (9000, 42000),
                  S: (25000, 240000)}[line]
        v = R.randrange(lo, hi)
        return v * 100 if R.random() < .6 else v * 100 + R.randrange(1, 99)
    lo, hi = {H: (1800, 16000), TOP: (900, 3000), GRP: (900, 4000),
              CI: (600, 4000), T: (1200, 9000), S: (6000, 48000)}[line]
    if monthly:
        lo, hi = lo // 12 + 50, hi // 12 + 60
    v = R.randrange(lo, hi)
    return v * 100 + (R.choice([0, 0, 50, 25, 75]) if R.random() < .5 else 0)


def sum_insured(line, cur):
    if cur == 'INR':
        r = {H: [500000, 1000000, 1500000, 2500000], TOP: [2000000, 5000000,
                                                         10000000],
             GRP: [300000, 500000], CI: [1000000, 2500000],
             T: [10000000, 20000000, 15000000], S: [500000, 1000000,
                                                    2500000]}[line]
        return R.choice(r) * 100
    r = {H: [150000, 500000, 1000000, 2500000], TOP: [500000],
         GRP: [150000, 250000], CI: [250000, 500000], T: [1000000, 2000000,
                                                         3500000],
         S: [250000, 500000]}[line]
    return R.choice(r) * 100


def si_text(v, cur):
    if cur == 'INR' and R.random() < .45:
        return lakh_words(v)
    return money(v, cur)


class Mail:
    def __init__(self):
        self.ev = {}       # expect key -> printed evidence (str or list)
        self.exp = {}


def finish(m_exp, evidence, body, always=('kind', 'kind_alt', 'insurer',
                                          'insurer_aliases', 'claim_status',
                                          'end_reason', 'bank',
                                          'bank_aliases', 'country')):
    """Keeps a label only when its printed evidence is in the body."""
    out = {}
    for k, v in m_exp.items():
        if v is None:
            continue
        if k in always:
            out[k] = v
            continue
        if k == 'currency':
            continue
        ev = evidence.get(k)
        if ev is None:
            continue
        evs = ev if isinstance(ev, list) else [ev]
        if all(e in body for e in evs):
            out[k] = v
    # currency only when some money of the mail is printed
    if m_exp.get('currency'):
        out['currency'] = m_exp['currency']
    if 'currency' in m_exp and not any(
            k in out for k in ('premium_minor', 'sum_insured_minor',
                               'claim_amount_minor', 'principal_minor',
                               'maturity_amount_minor')):
        out.pop('currency', None)
    return out


LAYOUTS = ['html_kv', 'html_header', 'text_kv', 'text_header', 'prose',
           'oneliner']
LAYOUT_W = [24, 12, 24, 10, 20, 10]


def choose_layout():
    return R.choices(LAYOUTS, LAYOUT_W)[0]


def ins_case(i, line, kind, facts, prose, oneliner, subjects, exp, ev,
             intro, outro, tags, recv, kind_alt=None, layout=None):
    p = person()
    layout = layout or choose_layout()
    rich = R.random() < .45
    sig = signature(i, rich)
    body = render(layout, p, intro, facts, outro, sig, prose=prose,
                  oneliner=oneliner)
    mods = []
    if layout != 'oneliner':
        r = R.random()
        if r < .11 and i['country'] == 'AE':
            body = first_line(body, R.choice(ARABIC_FIRST))
            mods.append('arabic_first')
        elif r < .17 and i['country'] == 'IN':
            body = first_line(body, R.choice(HINDI_FIRST))
            mods.append('hindi_first')
    frm = sender(i)
    subj = R.choice(subjects)
    sent = '%s at %02d:%02d' % (fd(recv, 'Day, d Month y'), R.randrange(7, 22),
                                R.randrange(60))
    r = R.random()
    if layout != 'oneliner' and r < .12:
        frm, subj, body = forward(frm, subj, sent, body, p)
        mods.append('forwarded')
    elif layout in ('text_kv', 'prose', 'text_header') and r < .20:
        frm, subj, body = quoted(frm, subj, sent, body, p)
        mods.append('quoted_reply')
    elif layout != 'oneliner' and r < .25:
        body = insurer_reply(body, p, digits(4))
        subj = 'RE: Query on my policy'
        mods.append('insurer_reply')
    if rich:
        mods.append('sig_numbers')
    e = dict(exp)
    e['kind'] = kind
    if kind_alt:
        e['kind_alt'] = kind_alt
    e['insurer'] = i['name']
    e['insurer_aliases'] = i['aliases']
    fin = finish(e, ev, body)
    recv_dt = '%sT%02d:%02d:00+04:00' % (iso(recv), R.randrange(6, 23),
                                         R.randrange(60))
    return dict(from_=frm, subject=subj, body=body, received_at=recv_dt,
                expect=fin, tags=tags + [layout] + mods, country=i['country'])


def pick_insurer(lines):
    cands = [i for i in INSURERS if any(l in i['lines'] for l in lines)]
    i = R.choice(cands)
    line = R.choice([l for l in lines if l in i['lines']])
    return i, line


def t_renewal():
    i, line = pick_insurer([H, TOP, GRP, CI])
    cur = pick_cur(i)
    recv = rdate()
    due = plus(recv, R.randrange(10, 50))
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    prem = premium_for(line, cur)
    si = sum_insured(line, cur)
    pref = R.choice([ref, ref, masked(ref), masked(ref, '*')])
    ds = R.choice(DATE_STYLES)
    due_t = fd(due, ds)
    prem_t = money(prem, cur)
    si_t = si_text(si, cur)
    due_lbl = R.choice(['Policy expiry date', 'Renewal due date',
                        'Expiry Date', 'Renew by', 'Cover ends on',
                        'Due date'])
    prem_lbl = R.choice(['Renewal premium', 'Total premium payable',
                         'Premium (incl. VAT)' if cur == 'AED' else
                         'Premium (incl. GST)', 'Amount payable'])
    facts = [('Policy number', pref), ('Plan', plan),
             (R.choice(['Sum insured', 'Cover amount', 'Sum insured'] if
                       cur == 'INR' else ['Sum insured', 'Annual limit',
                                          'Cover amount']), si_t),
             (due_lbl, due_t), (prem_lbl, prem_t)]
    R.shuffle(facts)
    extra_trap = None
    if cur == 'AED' and R.random() < .35:
        base = prem * 100 // 105
        vat = prem - base
        facts.insert(-1, ('VAT 5%', money(vat, cur, 0)))
        facts = [(('Total payable (incl. VAT)' if v == prem_t else k), v)
                 for k, v in facts]
        extra_trap = 'vat'
    if cur == 'INR' and R.random() < .3:
        facts.append(('Renew online in 2 minutes', 'Pay via UPI, card or '
                      'netbanking'))
    if R.random() < .3:
        facts.append(('Members covered', R.choice(['Self, Spouse, 2 '
                                                   'Children', 'Self',
                                                   'Self and Spouse',
                                                   '4 members'])))
    prose = R.choice([
        'Your {plan} (policy {ref}) is due for renewal on {due}. The renewal '
        'premium is {prem} for a sum insured of {si}. Renew before the due '
        'date to keep your waiting period benefits.',
        'This is a reminder that your {plan}, policy no. {ref}, expires on '
        '{due}. To continue your cover of {si}, please pay {prem}.',
        'We value your trust. Policy {ref} ({plan}) will expire on {due}; '
        'renew now for {prem} and stay protected with cover up to {si}.',
    ]).format(plan=plan, ref=pref, due=due_t, prem=prem_t, si=si_t)
    one = R.choice([
        'Renewal reminder: policy %s expires on %s. Premium %s. Renew at '
        '%s/renew' % (pref, due_t, prem_t, i['domain']),
        'Your %s is due for renewal on %s. Premium payable %s.' % (
            plan, due_t, prem_t),
    ])
    subjects = ['Renewal reminder for your %s' % plan,
                'Your policy %s is due for renewal' % pref,
                'Action needed: renew before %s' % fd(due, 'd Mon y'),
                'Policy renewal notice', 'Don\'t let your cover lapse',
                '%s - Renewal Notice' % i['display']]
    exp = dict(policy_kind=pk, renews_on=iso(due), premium_minor=prem,
               currency=cur, sum_insured_minor=si,
               policy_last4=last4(pref))
    ev = dict(policy_kind=plan, renews_on=due_t, premium_minor=prem_t,
              currency=prem_t, sum_insured_minor=si_t, policy_last4=pref)
    intro = R.choice(['Your policy is due for renewal. Details below.',
                      'Please find your renewal notice below.',
                      'Thank you for choosing us. Your cover is coming up '
                      'for renewal.'])
    outro = R.choice(['Ignore if already paid.', 'Renew online, through the '
                      'app or with your advisor.', 'For queries call us.'])
    return ins_case(i, line, 'renewal_due', facts, prose, one, subjects, exp,
                    ev, intro, outro, ['renewal', line] +
                    ([extra_trap] if extra_trap else []), recv)


def t_life_due():
    i, line = pick_insurer([T, S])
    cur = pick_cur(i)
    recv = rdate()
    due = plus(recv, R.randrange(5, 40))
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    monthly = cur == 'AED' and R.random() < .5
    prem = premium_for(line, cur, monthly)
    mode = 'Monthly' if monthly else R.choice(['Yearly', 'Annual',
                                               'Half-yearly', 'Quarterly'])
    pref = R.choice([ref, ref, masked(ref)])
    due_t = fd(due)
    prem_t = money(prem, cur)
    facts = [('Policy No.', pref), ('Plan name', plan),
             ('Premium due date', due_t), ('Premium amount', prem_t),
             ('Payment mode', mode)]
    if R.random() < .4:
        facts.append(('Grace period', '%d days' % R.choice([15, 30, 31])))
    if R.random() < .3:
        facts.insert(0, ('Life assured', person()))
    prose = R.choice([
        'The {mode} premium of {prem} for your {plan} policy {ref} falls due '
        'on {due}. Pay on time to keep your family protected.',
        'Premium for policy {ref} ({plan}) is due on {due}. Amount: {prem}, '
        'mode {mode}.',
    ]).format(mode=mode.lower(), prem=prem_t, plan=plan, ref=pref, due=due_t)
    one = 'Premium of %s for policy no %s is due on %s. Ignore if paid.' % (
        prem_t, pref, due_t)
    subjects = ['Premium due reminder', 'Your premium is due on %s'
                % fd(due, 'd Mon y'), 'Reminder: premium due for policy %s'
                % pref, 'Gentle reminder - renewal premium due',
                'Premium Due Notice']
    exp = dict(policy_kind=pk, renews_on=iso(due), premium_minor=prem,
               currency=cur, policy_last4=last4(pref))
    ev = dict(policy_kind=plan, renews_on=due_t, premium_minor=prem_t,
              policy_last4=pref)
    return ins_case(i, line, 'renewal_due', facts, prose, one, subjects, exp,
                    ev, 'Your premium is due soon.', 'Pay online or through '
                    'auto debit.', ['life_due', line], recv)


def t_autodebit():
    i, line = pick_insurer([H, T, S, CI])
    cur = pick_cur(i)
    recv = rdate()
    deb = plus(recv, R.randrange(3, 15))
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    prem = premium_for(line, cur, cur == 'AED' and line in (T, S))
    card = digits(4)
    pref = R.choice([ref, masked(ref)])
    deb_t = fd(deb)
    prem_t = money(prem, cur)
    instr = R.choice(['card ending %s' % card, 'credit card XXXX XXXX XXXX %s'
                      % card, 'bank account ending %s' % card,
                      'e-mandate (UMRN ...%s)' % card if cur == 'INR' else
                      'direct debit account ****%s' % card])
    facts = [('Policy number', pref), ('Product', plan),
             ('Debit date', deb_t), ('Amount to be debited', prem_t),
             ('Payment instruction', instr)]
    prose = R.choice([
        'We will collect {prem} from your {instr} on {deb} towards the '
        'premium of your {plan}, policy {ref}. Please keep enough balance.',
        'Your auto debit of {prem} for policy {ref} ({plan}) is scheduled on '
        '{deb} from your {instr}.',
    ]).format(prem=prem_t, instr=instr, deb=deb_t, plan=plan, ref=pref)
    one = 'Auto debit of %s for policy %s from %s is scheduled on %s.' % (
        prem_t, pref, instr, deb_t)
    subjects = ['Upcoming auto debit for your premium', 'Your premium will '
                'be debited on %s' % fd(deb, 'd Mon y'), 'Auto-pay '
                'reminder', 'Standing instruction: premium collection',
                'Advance intimation of premium debit']
    exp = dict(policy_kind=pk, renews_on=iso(deb), premium_minor=prem,
               currency=cur, policy_last4=last4(pref))
    ev = dict(policy_kind=plan, renews_on=deb_t, premium_minor=prem_t,
              policy_last4=pref)
    return ins_case(i, line, 'renewal_due', facts, prose, one, subjects, exp,
                    ev, 'This is an advance notice of your premium '
                    'collection.', 'No action is needed if your balance is '
                    'sufficient.', ['autodebit', line], recv)


def t_grace():
    i, line = pick_insurer([T, S, H])
    cur = pick_cur(i)
    recv = rdate()
    due = plus(recv, -R.randrange(5, 25))
    gend = plus(due, R.choice([15, 30]))
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    prem = premium_for(line, cur)
    pref = R.choice([ref, masked(ref)])
    due_t, gend_t, prem_t = fd(due), fd(gend), money(prem, cur)
    with_due = R.random() < .7
    facts = [('Policy No', pref), ('Plan', plan)]
    if with_due:
        facts.append(('Premium due on', due_t))
    facts += [('Grace period ends', gend_t), ('Outstanding premium', prem_t)]
    prose = ('Your premium of {prem} for {plan} policy {ref}{d} has not been '
             'received. Your policy is in the grace period, which ends on '
             '{g}. Please pay before then to avoid a lapse.').format(
        prem=prem_t, plan=plan, ref=pref, g=gend_t,
        d=(', due on %s,' % due_t) if with_due else '')
    one = 'Premium %s for policy %s is unpaid. Grace period ends %s.' % (
        prem_t, pref, gend_t)
    subjects = ['Your policy is in grace period', 'Premium unpaid: act '
                'before %s' % fd(gend, 'd Mon y'), 'Grace period reminder',
                'Avoid lapse of your policy']
    exp = dict(policy_kind=pk, premium_minor=prem, currency=cur,
               policy_last4=last4(pref))
    ev = dict(policy_kind=plan, premium_minor=prem_t, policy_last4=pref)
    if with_due:
        exp['renews_on'] = iso(due)
        ev['renews_on'] = due_t
    return ins_case(i, line, 'renewal_due', facts, prose, one, subjects, exp,
                    ev, 'We have not received your premium yet.',
                    'Pay now to keep your cover active.',
                    ['grace', line] + ([] if with_due else ['no_due_date']),
                    recv)


def t_receipt():
    i, line = pick_insurer([H, T, S, TOP, CI])
    cur = pick_cur(i)
    recv = rdate()
    paid = plus(recv, -R.randrange(0, 3))
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    prem = premium_for(line, cur, cur == 'AED' and line in (T, S) and
                       R.random() < .5)
    pref = R.choice([ref, ref, masked(ref)])
    paid_t, prem_t = fd(paid), money(prem, cur)
    rcpt = 'R%s' % digits(10)
    facts = [('Receipt No.', rcpt), ('Policy No.', pref), ('Plan', plan),
             ('Amount received', prem_t), ('Date of payment', paid_t),
             ('Mode', R.choice(['Credit Card', 'UPI', 'Net Banking',
                                'Auto Debit', 'Apple Pay', 'Cheque']))]
    nxt = nxt_t = None
    if line in (T, S) and R.random() < .7:
        nxt = plus_months(paid, R.choice([1, 3, 6, 12]))
        nxt_t = fd(nxt)
        facts.append(('Next premium due', nxt_t))
    elif line in (H, TOP, CI) and R.random() < .5:
        nxt = plus(plus_months(paid, 12), -1)
        nxt_t = fd(nxt)
        facts.append(('Policy valid till', nxt_t))
    if cur == 'INR' and R.random() < .3:
        facts.append(('GSTIN', '27AAB%s1Z%s' % (''.join(R.choice(
            string.ascii_uppercase) for _ in range(2)) + digits(4),
            R.choice(string.ascii_uppercase))))
    prose = R.choice([
        'We have received {prem} on {paid} towards your {plan} policy {ref}. '
        'Thank you for your payment.',
        'Thank you! Your payment of {prem} dated {paid} for policy {ref} '
        '({plan}) has been successfully processed.',
    ]).format(prem=prem_t, paid=paid_t, plan=plan, ref=pref)
    if nxt:
        prose += ' Your next due date is %s.' % nxt_t
    one = 'Payment of %s received on %s for policy %s. Thank you.' % (
        prem_t, paid_t, pref)
    subjects = ['Premium receipt', 'Payment received - thank you',
                'Premium paid acknowledgement for policy %s' % pref,
                'Your premium receipt %s' % rcpt, 'Payment confirmation']
    exp = dict(policy_kind=pk, paid_on=iso(paid), premium_minor=prem,
               currency=cur, policy_last4=last4(pref))
    ev = dict(policy_kind=plan, paid_on=paid_t, premium_minor=prem_t,
              policy_last4=pref)
    if nxt:
        exp['renews_on'] = iso(nxt)
        ev['renews_on'] = nxt_t
    return ins_case(i, line, 'premium_paid', facts, prose, one, subjects,
                    exp, ev, 'Thank you for your premium payment.',
                    'Keep this receipt for your records' + (
                        ' and for tax benefit under section 80D.' if
                        cur == 'INR' and line in (H, TOP) else '.'),
                    ['receipt', line], recv)


def t_issued():
    i, line = pick_insurer([H, T, S, TOP, GRP, CI])
    cur = pick_cur(i)
    recv = rdate()
    start = plus(recv, R.randrange(-3, 10))
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    prem = premium_for(line, cur)
    si = sum_insured(line, cur)
    pref = ref
    start_t, prem_t, si_t = fd(start), money(prem, cur), si_text(si, cur)
    life = line in (T, S)
    if life:
        end = plus_months(start, 12)
        end_lbl = 'Next premium due'
        term = R.choice([10, 15, 20, 25, 30])
        mat_lbl = ('Policy term', '%d years' % term)
    else:
        end = plus(plus_months(start, 12), -1)
        end_lbl = R.choice(['Policy end date', 'Expiry date', 'Valid until'])
        mat_lbl = None
    end_t = fd(end)
    facts = [('Policy number', pref), ('Plan', plan),
             ('Start date' if not life else 'Date of commencement', start_t),
             (end_lbl, end_t), ('Sum insured' if not life else 'Sum assured',
                                si_t), ('Premium', prem_t)]
    if mat_lbl:
        facts.append(mat_lbl)
    if line == GRP:
        facts.insert(1, ('Employer', R.choice(['Sample Trading LLC',
                                               'Demo Logistics FZE',
                                               'Example Tech Pvt Ltd'])))
        facts.insert(2, ('Member ID', 'M%s' % digits(8)))
    if R.random() < .3:
        facts.append(('Nominee', person()))
    hdr_period = not life and R.random() < .4
    if hdr_period:
        facts = [f for f in facts if f[0] not in ('Start date', end_lbl)]
        facts.insert(2, ('Period of insurance', '%s to %s' % (start_t,
                                                               end_t)))
    prose = ('Welcome! Your {plan} has been issued. Policy number {ref}, '
             'cover starts {s} and {e_word} {e}. Sum {sa} {si}, premium '
             '{prem}.').format(plan=plan, ref=pref, s=start_t,
                               e_word='your next premium is due on' if life
                               else 'runs until', e=end_t,
                               sa='assured' if life else 'insured', si=si_t,
                               prem=prem_t)
    one = 'Your policy %s is issued. Cover from %s. Premium %s.' % (
        pref, start_t, prem_t)
    subjects = ['Welcome to %s' % i['display'], 'Your policy documents',
                'Policy issued: %s' % pref, 'Your %s is active' % plan,
                'Policy Schedule and Certificate of Insurance',
                'Welcome kit for policy %s' % pref]
    exp = dict(policy_kind=pk, start_on=iso(start), renews_on=iso(end),
               premium_minor=prem, currency=cur, sum_insured_minor=si,
               policy_last4=last4(pref))
    ev = dict(policy_kind=plan, start_on=start_t, renews_on=end_t,
              premium_minor=prem_t, sum_insured_minor=si_t,
              policy_last4=pref)
    return ins_case(i, line, 'policy_issued', facts, prose, one, subjects,
                    exp, ev, 'Congratulations, your policy is now in force.',
                    'Your policy documents are attached.' + (
                        ' You have a 30 day free look period.' if
                        i['country'] == 'IN' else ''),
                    ['issued', line] + (['period_row'] if hdr_period else
                                        []), recv)


CLAIM_WORDS = {
    'submitted': ['We have received your claim', 'Your claim has been '
                  'registered', 'Claim intimation received'],
    'approved': ['Your claim has been approved', 'We are pleased to inform '
                 'you that your claim is approved', 'Cashless authorisation '
                 'approved'],
    'paid': ['Your claim has been settled', 'Claim payment processed',
             'We have paid your claim'],
    'rejected': ['We regret to inform you that your claim has been declined',
                 'Your claim has been rejected', 'Claim repudiated'],
    'info_requested': ['We need more documents to process your claim',
                       'Your claim is on hold pending documents',
                       'Additional information required for your claim'],
}


def t_claim(status):
    i, line = pick_insurer([H, TOP, GRP, CI])
    cur = pick_cur(i)
    recv = rdate()
    ref = policy_ref(i, line)
    clm = R.choice(['CLM/%s/%s' % (recv.year, digits(6)),
                    'RR-HS%s-%s' % (str(recv.year)[2:], digits(7)),
                    '%s%s' % (digits(2), digits(9)), 'CL-%s' % digits(8)])
    amt_ = R.randrange(350, 48000) * 100 + R.choice([0, 0, 50, 75])
    if cur == 'INR':
        amt_ = R.randrange(4000, 380000) * 100
    show_pol = R.random() < .65
    pref = R.choice([ref, masked(ref)])
    amt_t = money(amt_, cur)
    patient = person()
    hosp = R.choice(['Sample Specialty Hospital', 'Demo Medical Centre',
                     'Example Multispeciality Clinic', 'Test Care Hospital'])
    head = R.choice(CLAIM_WORDS[status])
    facts = [('Claim number', clm)]
    if show_pol:
        facts.append(('Policy number', pref))
    facts += [('Patient name', patient), ('Hospital / Provider', hosp)]
    amt_lbl = {'submitted': 'Amount claimed', 'approved': 'Approved amount',
               'paid': 'Amount paid', 'rejected': 'Claimed amount',
               'info_requested': 'Claim amount'}[status]
    second = None
    if status in ('approved', 'paid') and R.random() < .4:
        claimed = amt_ + R.randrange(1, 40) * 1000
        second = ('Amount claimed', money(claimed, cur))
        facts.append(second)
    facts.append((amt_lbl, amt_t))
    if status == 'paid':
        facts.append(('Paid to', 'account ending %s' % digits(4)))
        facts.append(('Payment date', fd(recv)))
    if status == 'rejected':
        facts.append(('Reason', R.choice(['Pre-existing condition within '
                                          'waiting period', 'Treatment not '
                                          'covered under the policy',
                                          'Policy was not in force on the '
                                          'date of treatment'])))
    if status == 'info_requested':
        facts.append(('Documents needed', R.choice([
            'Original discharge summary and itemised bill',
            'Doctor prescription and lab reports',
            'Cancelled cheque and KYC'])))
    if status == 'submitted' and R.random() < .5:
        facts.append(('Expected decision by', fd(plus(recv, 15))))
    prose = '%s. Claim number %s%s for %s at %s; %s %s.' % (
        head, clm, (' under policy %s' % pref) if show_pol else '', patient,
        hosp, amt_lbl.lower(), amt_t)
    if second:
        prose += ' %s: %s.' % second
    one = '%s. Claim %s, %s %s.' % (head, clm, amt_lbl.lower(), amt_t)
    subjects = {'submitted': ['Claim registered: %s' % clm, 'We received '
                              'your claim', 'Claim acknowledgement'],
                'approved': ['Claim approved', 'Good news about claim %s'
                             % clm, 'Pre-authorisation approved'],
                'paid': ['Claim settled', 'Claim payment advice %s' % clm,
                         'Your reimbursement has been paid'],
                'rejected': ['Claim decision', 'Update on claim %s' % clm,
                             'Claim repudiation letter'],
                'info_requested': ['Documents required for claim %s' % clm,
                                   'Action required on your claim',
                                   'Claim query raised']}[status]
    exp = dict(claim_status=status, claim_amount_minor=amt_, currency=cur)
    ev = dict(claim_amount_minor=amt_t)
    if show_pol:
        exp['policy_last4'] = last4(pref)
        ev['policy_last4'] = pref
    return ins_case(i, line, 'claim_update', facts, prose, one, subjects,
                    exp, ev, head + '.', 'For any help, reply to this mail '
                    'quoting your claim number.', ['claim', status, line] + (
                        ['two_amounts'] if second else []), recv)


def t_lapsed(revival):
    i, line = pick_insurer([T, S, H])
    cur = pick_cur(i)
    recv = rdate()
    due = plus(recv, -R.randrange(40, 120))
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    pref = R.choice([ref, masked(ref)])
    due_t = fd(due)
    facts = [('Policy number', pref), ('Plan', plan),
             ('Unpaid premium due on', due_t),
             ('Policy status', 'Lapsed')]
    if revival:
        rv = R.randrange(20000, 300000) * 100 if cur == 'INR' else \
            R.randrange(800, 9000) * 100
        facts.append(('Amount to revive (incl. interest)', money(rv, cur)))
        facts.append(('Revive before', fd(plus(due, 365 * 2))))
        prose = ('Your {plan} policy {ref} has lapsed as the premium due on '
                 '{due} was not paid. You can still revive it before {rb} by '
                 'paying the arrears with interest.').format(
            plan=plan, ref=pref, due=due_t, rb=facts[-1][1])
    else:
        prose = ('Your {plan} policy {ref} has lapsed because the premium due '
                 'on {due} was not paid within the grace period. Cover under '
                 'the policy has ceased and no claims will be payable.'
                 ).format(plan=plan, ref=pref, due=due_t)
    one = 'Policy %s has lapsed due to non payment of premium due %s.' % (
        pref, due_t)
    subjects = ['Your policy has lapsed', 'Policy %s status: Lapsed' % pref,
                'Important: lapse of your policy'] + (
        ['Revive your lapsed policy'] if revival else [])
    exp = dict(policy_kind=pk, policy_last4=last4(pref))
    ev = dict(policy_kind=plan, policy_last4=pref)
    if revival:
        kind, alt = 'renewal_due', 'policy_ended'
    else:
        kind, alt = 'policy_ended', None
        exp['end_reason'] = 'lapsed'
    return ins_case(i, line, kind, facts, prose, one, subjects, exp, ev,
                    'Important information about your policy.',
                    'Contact your advisor for help.', ['lapsed', line] + (
                        ['revival'] if revival else []), recv, kind_alt=alt)


def t_cancelled():
    i, line = pick_insurer([H, TOP, T, CI])
    cur = pick_cur(i)
    recv = rdate()
    eff = plus(recv, -R.randrange(0, 10))
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    refund = R.randrange(200, 6000) * 100 + R.choice([0, 50])
    if cur == 'INR':
        refund = R.randrange(1500, 40000) * 100
    free_look = cur == 'INR' and R.random() < .5
    pref = R.choice([ref, masked(ref)])
    eff_t, ref_t = fd(eff), money(refund, cur)
    facts = [('Policy number', pref), ('Plan', plan),
             ('Cancellation effective', eff_t), ('Refund amount', ref_t),
             ('Refund to', R.choice(['original payment card',
                                     'account ending %s' % digits(4)]))]
    if free_look:
        facts.insert(2, ('Reason', 'Cancelled within free look period'))
    prose = ('As requested, your {plan} policy {ref} has been cancelled with '
             'effect from {eff}{fl}. A refund of {rf} will reach you in 7 to '
             '10 working days.').format(plan=plan, ref=pref, eff=eff_t,
                                        rf=ref_t,
                                        fl=' under the free look provision'
                                        if free_look else '')
    one = 'Policy %s cancelled w.e.f. %s. Refund %s initiated.' % (
        pref, eff_t, ref_t)
    subjects = ['Policy cancellation confirmed', 'Your cancellation request '
                'is complete', 'Refund initiated for policy %s' % pref,
                'Free look cancellation processed' if free_look else
                'Cancellation of policy']
    exp = dict(policy_kind=pk, policy_last4=last4(pref),
               end_reason='cancelled')
    ev = dict(policy_kind=plan, policy_last4=pref)
    return ins_case(i, line, 'policy_ended', facts, prose, one, subjects, exp,
                    ev, 'Your cancellation request has been processed.',
                    'We are sorry to see you go.', ['cancelled', line] + (
                        ['free_look'] if free_look else []), recv)


def t_surrendered():
    i, line = pick_insurer([S])
    cur = pick_cur(i)
    recv = rdate()
    ref = policy_ref(i, line)
    plan, pk = plan_for(i, line)
    sv = R.randrange(60000, 900000) * 100 if cur == 'INR' else \
        R.randrange(4000, 60000) * 100
    pref = R.choice([ref, masked(ref)])
    sv_t = money(sv, cur)
    facts = [('Policy number', pref), ('Plan', plan),
             ('Surrender value paid', sv_t),
             ('Date of surrender', fd(recv)),
             ('Credited to', 'account ending %s' % digits(4))]
    prose = ('Your request to surrender policy {ref} ({plan}) is complete. '
             'The surrender value of {sv} has been credited to your bank '
             'account. The policy is now terminated.').format(
        ref=pref, plan=plan, sv=sv_t)
    one = 'Surrender of policy %s processed. %s credited.' % (pref, sv_t)
    subjects = ['Surrender request processed', 'Policy surrender '
                'confirmation', 'Payout of surrender value']
    exp = dict(policy_kind=pk, policy_last4=last4(pref),
               end_reason='surrendered')
    ev = dict(policy_kind=plan, policy_last4=pref)
    return ins_case(i, line, 'policy_ended', facts, prose, one, subjects, exp,
                    ev, 'Your surrender request has been completed.',
                    'Thank you for being with us.', ['surrendered', line],
                    recv)


def gen_insurance():
    plan = ([t_renewal] * 18 + [t_life_due] * 10 + [t_autodebit] * 10 +
            [t_grace] * 6 + [t_receipt] * 14 + [t_issued] * 12)
    out = [f() for f in plan]
    for st, n in [('submitted', 5), ('approved', 5), ('paid', 6),
                  ('rejected', 4), ('info_requested', 4)]:
        out += [t_claim(st) for _ in range(n)]
    out += [t_lapsed(False) for _ in range(2)]
    out += [t_lapsed(True) for _ in range(2)]
    out += [t_cancelled() for _ in range(4)]
    out += [t_surrendered() for _ in range(2)]
    R.shuffle(out)
    cases = []
    for n, c in enumerate(out, 1):
        cases.append(dict(id='ins4-%03d' % n, source=c['expect']['kind'],
                          tags=c['tags'], country=c['country'],
                          **{'from': c['from_']}, subject=c['subject'],
                          body=c['body'], received_at=c['received_at'],
                          expect=c['expect']))
    return cases


# ------------------------------------------------- insurance negatives

def neg_ins(cls, frm, subject, body, recv=None):
    recv = recv or rdate()
    return dict(source='neg_' + cls, tags=[cls], **{'from': frm},
                subject=subject, body=body,
                received_at='%sT10:%02d:00+04:00' % (iso(recv),
                                                     R.randrange(60)),
                expect=None)


def gen_insurance_negatives():
    out = []
    ae = [i for i in INSURERS if i['country'] == 'AE']
    inn = [i for i in INSURERS if i['country'] == 'IN']
    for _ in range(5):  # product promotions with dates and amounts
        i = R.choice(INSURERS)
        cur = 'INR' if i['country'] == 'IN' else 'AED'
        d = rdate()
        out.append(neg_ins('promo', sender(i), R.choice([
            'Health cover from just %s a month' % money(R.randrange(300, 900)
                                                         * 100, cur),
            'Last chance: 15%% off till %s' % fd(d, 'd Mon y'),
            'Secure your family with a term plan']),
            '%s\n\nGet a %s with sum insured up to %s starting at %s per '
            'month. Offer valid till %s. Buy now at %s.\n\nT&C apply. This is '
            'a promotional message.' % (greeting(person()),
                                        R.choice(['health plan',
                                                  'term plan']),
                                        money(100000000, cur),
                                        money(R.randrange(400, 1200) * 100,
                                              cur), fd(d), i['domain'])))
    for _ in range(4):  # quotes not bought
        i = R.choice(INSURERS)
        cur = 'INR' if i['country'] == 'IN' else 'AED'
        out.append(neg_ins('quote', sender(i), 'Your quote %s is ready' %
                           ('Q%s' % digits(8)),
                           '%s\n\nThank you for your interest. Quote no. '
                           'Q%s for a Health Insurance plan: premium %s for '
                           'sum insured %s. This quote is valid until %s. '
                           'Complete your purchase to get covered.\n\nThis is '
                           'not a policy document.' % (
                               greeting(person()), digits(8),
                               money(premium_for(H, cur), cur),
                               money(sum_insured(H, cur), cur),
                               fd(plus(rdate(), 30)))))
    for _ in range(3):  # OTP / login
        i = R.choice(INSURERS)
        out.append(neg_ins('otp', sender(i), 'OTP for login',
                           '%s is your one time password to log in to your '
                           'policy account. Valid for 10 minutes. Do not share'
                           ' it with anyone. Policy servicing: %s' % (
                               digits(6), tel(i))))
    for _ in range(3):  # EMI / loan reminders (due date + amount)
        b = R.choice(['Sample Finance', 'Demo Housing Finance',
                      'Example Bank'])
        cur = R.choice(['AED', 'INR'])
        out.append(neg_ins('loan_emi', '%s <emi@%s.example>' % (
            b, b.split()[0].lower()), 'EMI due reminder',
            '%s\n\nYour loan EMI of %s for loan account %s is due on %s. '
            'Please keep sufficient balance in your account to avoid '
            'penal charges.' % (greeting(person()),
                                money(R.randrange(2000, 60000) * 100, cur),
                                'LN%s' % digits(10), fd(rdate()))))
    subs = [('Netflix', 'info@account.netflix.com', 'Your membership renews '
             'on %s', 'Your plan renews on %s for %s.'),
            ('Apple', 'no_reply@email.apple.com', 'iCloud+ renewal',
             'Your iCloud+ 2 TB storage plan renews on %s. You will be '
             'charged %s.'),
            ('GoDaddy', 'renewals@godaddy.com', 'Domain renewal due %s',
             'Your domain sample-test.ae expires on %s. Renew now for %s.'),
            ('RTA Dubai', 'noreply@rta.ae', 'Vehicle registration renewal',
             'Your vehicle registration expires on %s. Renewal fee %s. '
             'Insurance must be valid before renewal.'),
            ('ICP', 'noreply@icp.gov.ae', 'Emirates ID renewal %s',
             'Your Emirates ID expires on %s. Renewal fee %s.'),
            ('Gold\'s Gym', 'members@goldsgym.example', 'Membership renewal',
             'Your annual membership renews on %s at %s.'),
            ('Amazon Prime', 'prime@amazon.ae', 'Prime renews on %s',
             'Your Prime membership renews on %s for %s.'),
            ('du', 'billing@du.ae', 'Your du bill', 'Your bill of %2$s is '
             'due on %1$s.')]
    for name, addr, subj, txt in subs:  # renewals that are not insurance
        d = rdate()
        a = money(R.randrange(20, 900) * 100, 'AED')
        body = txt.replace('%2$s', a).replace('%1$s', fd(d)) if '%2$s' in \
            txt else txt % (fd(d), a)
        s = subj % fd(d, 'd Mon y') if '%s' in subj else subj
        out.append(neg_ins('other_renewal', '%s <%s>' % (name, addr), s,
                           body))
    for _ in range(3):  # hospital / pharmacy bills
        cur = R.choice(['AED', 'INR'])
        out.append(neg_ins('hospital_bill', 'Demo Hospital <billing@'
                           'demohospital.example>', 'Your invoice INV-%s' %
                           digits(6),
                           'Thank you for visiting. Invoice INV-%s dated %s. '
                           'Consultation and lab tests: %s. Co-pay collected: '
                           '%s. Insurance: %s, member card %s. The balance '
                           'will be billed to your insurer.' % (
                               digits(6), fd(rdate()),
                               money(R.randrange(300, 3000) * 100, cur),
                               money(R.randrange(20, 100) * 100, cur),
                               R.choice(INSURERS)['name'],
                               digits(12))))
    for _ in range(3):  # card statements with insurance line
        cur = R.choice(['AED', 'INR'])
        out.append(neg_ins('card_statement', 'Sample Bank <estatement@'
                           'samplebank.example>', 'Your credit card '
                           'statement', 'Statement date %s\nPayment due date '
                           '%s\nTotal amount due %s\nMinimum due %s\n\n'
                           'Transactions:\n%s  %s INSURANCE PREMIUM  %s\n%s  '
                           'SUPERMARKET  %s' % (
                               fd(rdate()), fd(rdate()),
                               money(R.randrange(2000, 20000) * 100, cur),
                               money(R.randrange(100, 900) * 100, cur),
                               fd(rdate(), 'dmy/'),
                               R.choice(INSURERS)['name'].upper(),
                               money(R.randrange(100, 900) * 100, cur),
                               fd(rdate(), 'dmy/'),
                               money(R.randrange(50, 400) * 100, cur))))
    for _ in range(2):  # survey after claim
        i = R.choice(INSURERS)
        out.append(neg_ins('survey', sender(i), 'How was your claim '
                           'experience?', '%s\n\nYou recently interacted with '
                           'our claims team. Tell us how we did in a 1 minute '
                           'survey. Your feedback helps us serve you better.'
                           % greeting(person())))
    for _ in range(2):  # HR group enrolment window
        out.append(neg_ins('hr_enrolment', 'HR Team <hr@sampletrading.'
                           'example>', 'Open enrolment: group medical '
                           'insurance', 'Hi all,\n\nThe open enrolment window '
                           'for our group medical insurance with %s runs from '
                           '%s to %s. Add dependants in the HR portal. Cost '
                           'per dependant %s per year.\n\nHR' % (
                               R.choice(ae)['name'], fd(rdate()),
                               fd(rdate()), money(R.randrange(2000, 6000) *
                                                  100, 'AED'))))
    for _ in range(2):  # newsletter / wellness
        i = R.choice(INSURERS)
        out.append(neg_ins('newsletter', sender(i), R.choice([
            '5 tips to stay healthy this winter', 'Your wellness newsletter',
            'World Heart Day: free check-up camp']),
            'Stay active, eat well and sleep on time. Book a free health '
            'check-up on %s at partner clinics. Walk 10,000 steps to earn '
            'rewards. Unsubscribe here.' % fd(rdate())))
    for _ in range(2):  # 80D / tax certificate request (not a premium event)
        i = R.choice(inn)
        out.append(neg_ins('kyc', sender(i), 'Complete your KYC',
                           '%s\n\nAs per regulatory guidelines please update '
                           'your KYC (PAN and Aadhaar) for all your policies '
                           'before %s. Ignore if already done.' % (
                               greeting(person()), fd(rdate()))))
    for _ in range(2):  # health check-up booked
        out.append(neg_ins('appointment', 'Demo Diagnostics <book@demodiag.'
                           'example>', 'Appointment confirmed',
                           'Your full body check-up is booked for %s at '
                           '08:30. Package price %s. Please fast for 10 hours.'
                           % (fd(rdate()), money(R.randrange(99, 499) * 100,
                                                 'AED'))))
    for _ in range(2):  # aggregator comparison ads
        out.append(neg_ins('aggregator', 'PolicyCompare <offers@policycompare'
                           '.example>', 'Compare term plans from %s/month' %
                           money(49000, 'INR', 2),
                           'Rs 1 Crore life cover starting %s per month. '
                           'Compare 40+ insurers. Renewal premium checker: '
                           'enter your policy number to see if you can save. '
                           'Offer ends %s.' % (money(49000, 'INR', 2),
                                               fd(rdate()))))
    for _ in range(2):  # mutual fund SIP confirmation
        out.append(neg_ins('sip', 'Sample AMC <service@sampleamc.example>',
                           'SIP instalment processed', 'Your SIP of %s in '
                           'Sample Flexi Cap Fund (folio %s) was processed on '
                           '%s. Units allotted 12.345 at NAV 81.0123.' % (
                               money(R.randrange(10, 250) * 10000, 'INR'),
                               digits(8), fd(rdate()))))
    for _ in range(2):  # agent recruitment / job
        i = R.choice(INSURERS)
        out.append(neg_ins('recruit', sender(i), 'Become an insurance advisor',
                           'Earn up to %s a month as a part time advisor. '
                           'Free training, no target for the first 3 months. '
                           'Apply before %s.' % (money(R.randrange(30, 90) *
                                                       100000, 'INR'),
                                                 fd(rdate()))))
    for _ in range(2):  # password reset / app update
        i = R.choice(INSURERS)
        out.append(neg_ins('account', sender(i), 'Your password was changed',
                           'The password for your customer portal account was '
                           'changed on %s at 21:14. If this was not you, call '
                           '%s.' % (fd(rdate()), tel(i))))
    for _ in range(2):  # travel insurance offer at airline checkout
        out.append(neg_ins('travel_upsell', 'Sample Airways <booking@sample'
                           'airways.example>', 'Your booking ABC%s' %
                           digits(3), 'Booking confirmed. Flight on %s. Total '
                           'paid %s. Add travel insurance for just %s per '
                           'person before you fly.' % (
                               fd(rdate()), money(R.randrange(900, 4000) *
                                                  100, 'AED'),
                               money(R.randrange(30, 90) * 100, 'AED'))))
    for _ in range(2):  # claim related generic: network hospital list update
        i = R.choice(INSURERS)
        out.append(neg_ins('network_update', sender(i), 'Network hospital '
                           'list updated', 'From %s, the following hospitals '
                           'are added to your cashless network: Sample '
                           'Hospital, Demo Clinic. Present your member card '
                           'for cashless treatment.' % fd(rdate())))
    for _ in range(2):  # premium calculator / illustration
        i = R.choice(inn)
        out.append(neg_ins('illustration', sender(i), 'Your benefit '
                           'illustration', 'Here is the benefit illustration '
                           'you asked for. Premium %s per year for 10 years; '
                           'projected maturity at 8%%: %s. Figures are not '
                           'guaranteed. Buy online to lock this premium.' % (
                               money(R.randrange(30, 200) * 100000, 'INR'),
                               money(R.randrange(500, 4000) * 100000,
                                     'INR'))))
    for _ in range(2):  # insurer webinar / event
        i = R.choice(INSURERS)
        out.append(neg_ins('event', sender(i), 'Join our webinar on '
                           'retirement planning', 'Join us on %s at 7 PM. '
                           'Topics: term vs endowment, how to claim faster, '
                           'what renewal really costs. Register free.' %
                           fd(rdate())))
    for _ in range(2):  # policy statement of account annual (no event)
        i = R.choice(inn)
        out.append(neg_ins('annual_statement_info', sender(i),
                           'Your annual statement is available',
                           '%s\n\nYour annual policy statement for FY '
                           '2025-26 is now available in the customer portal. '
                           'Log in to download it.' % greeting(person())))
    # FD-ish lookalikes from banks for the insurance reader
    for _ in range(2):
        out.append(neg_ins('bank_bancassurance', 'Sample Bank <offers@'
                           'samplebank.example>', 'Protect your savings',
                           'Customers with a fixed deposit above %s get life '
                           'cover worth 5 times the deposit at no extra cost. '
                           'Book before %s.' % (money(5000000, 'INR'),
                                                fd(rdate()))))
    return out


# ---------------------------------------------------------------- deposits

def bank(name, aliases, domain, country, islamic=False, display=None):
    return dict(name=name, aliases=aliases, domain=domain, country=country,
                islamic=islamic, display=display or name)


BANKS = [
    bank('Emirates NBD', ['emirates nbd', 'enbd'], 'emiratesnbd.com', 'AE'),
    bank('First Abu Dhabi Bank', ['first abu dhabi', 'fab'], 'bankfab.com',
         'AE'),
    bank('ADCB', ['adcb', 'abu dhabi commercial'], 'adcb.com', 'AE'),
    bank('Mashreq', ['mashreq'], 'mashreq.com', 'AE'),
    bank('Dubai Islamic Bank', ['dubai islamic', 'dib'], 'dib.ae', 'AE',
         islamic=True),
    bank('ADIB', ['adib', 'abu dhabi islamic'], 'adib.ae', 'AE',
         islamic=True),
    bank('Emirates Islamic', ['emirates islamic'], 'emiratesislamic.ae',
         'AE', islamic=True),
    bank('Sharjah Islamic Bank', ['sharjah islamic'], 'sib.ae', 'AE',
         islamic=True),
    bank('Al Hilal Bank', ['al hilal'], 'alhilalbank.ae', 'AE',
         islamic=True),
    bank('CBD', ['cbd', 'commercial bank of dubai'], 'cbd.ae', 'AE',
         display='Commercial Bank of Dubai'),
    bank('RAKBANK', ['rakbank', 'rak bank'], 'rakbank.ae', 'AE'),
    bank('Bank of Sharjah', ['bank of sharjah'], 'bankofsharjah.com', 'AE'),
    bank('Commercial Bank International', ['commercial bank international',
                                           'cbi'], 'cbiuae.com', 'AE'),
    bank('Arab Bank', ['arab bank'], 'arabbank.ae', 'AE'),
    bank('Citibank UAE', ['citibank', 'citi'], 'citibank.ae', 'AE'),
    bank('Standard Chartered', ['standard chartered'], 'sc.com', 'AE'),
    bank('Liv', ['liv'], 'liv.me', 'AE'),
    bank('State Bank of India', ['state bank', 'sbi'], 'sbi.co.in', 'IN'),
    bank('HDFC Bank', ['hdfc'], 'hdfcbank.net', 'IN'),
    bank('ICICI Bank', ['icici'], 'icicibank.com', 'IN'),
    bank('Axis Bank', ['axis'], 'axisbank.com', 'IN'),
    bank('Kotak Mahindra Bank', ['kotak'], 'kotak.com', 'IN'),
    bank('Yes Bank', ['yes bank'], 'yesbank.in', 'IN'),
    bank('IndusInd Bank', ['indusind'], 'indusind.com', 'IN'),
    bank('Punjab National Bank', ['punjab national', 'pnb'], 'pnb.co.in',
         'IN'),
    bank('Union Bank of India', ['union bank'], 'unionbankofindia.co.in',
         'IN'),
    bank('Indian Bank', ['indian bank'], 'indianbank.in', 'IN'),
    bank('Bank of India', ['bank of india'], 'bankofindia.co.in', 'IN'),
    bank('Karnataka Bank', ['karnataka bank'], 'karnatakabank.com', 'IN'),
    bank('Federal Bank', ['federal'], 'federalbank.co.in', 'IN'),
    bank('South Indian Bank', ['south indian'], 'southindianbank.com', 'IN'),
    bank('Karur Vysya Bank', ['karur vysya', 'kvb'], 'kvb.co.in', 'IN'),
    bank('Equitas Small Finance Bank', ['equitas'], 'equitasbank.com', 'IN'),
    bank('Ujjivan Small Finance Bank', ['ujjivan'], 'ujjivansfb.in', 'IN'),
    bank('Jana Small Finance Bank', ['jana'], 'janabank.com', 'IN'),
    bank('RBL Bank', ['rbl'], 'rblbank.com', 'IN'),
    bank('Bandhan Bank', ['bandhan'], 'bandhanbank.com', 'IN'),
    bank('Tamilnad Mercantile Bank', ['tamilnad mercantile', 'tmb'],
         'tmb.in', 'IN'),
]


def bsender(b):
    local = R.choice(['alerts', 'noreply', 'donotreply', 'termdeposits',
                      'service', 'customercare', 'e-advice', 'info'])
    sub = R.choice(['', '', 'mail.', 'notify.', 'em.'])
    return '%s <%s@%s%s>' % (b['display'], local, sub, b['domain'])


def fd_no(b):
    if b['country'] == 'AE':
        return R.choice(['TD%s' % digits(9), digits(13), '%s-%s-%s' % (
            digits(4), digits(6), digits(3)), 'IDP%s' % digits(8),
            '1%s' % digits(11)])
    return R.choice([digits(14), digits(12), digits(11),
                     '%s%s' % (R.choice(['50', '60', '91', '38']),
                               digits(10)), '%s/%s' % (digits(4),
                                                       digits(8))])


def dep_principal(cur):
    if cur == 'INR':
        return R.choice([25000, 50000, 75000, 100000, 150000, 200000,
                         250000, 300000, 400000, 500000, 1000000, 1500000,
                         2000000, 123456, 55555]) * 100
    if cur == 'USD':
        return R.choice([5000, 10000, 25000, 50000]) * 100
    return R.choice([10000, 25000, 50000, 75000, 100000, 150000, 250000,
                     500000, 32500]) * 100


def dep_rate(cur):
    if cur == 'INR':
        return R.choice([600, 650, 675, 700, 710, 725, 740, 750, 760, 775,
                         790, 800, 825, 850, 910])
    if cur == 'USD':
        return R.choice([425, 450, 480, 510])
    return R.choice([300, 325, 350, 375, 400, 410, 425, 450, 475, 500])


def mat_value(p, rbps, months, comp_per_year=4):
    if comp_per_year == 0:
        return int(round(p * (1 + rbps / 10000 * months / 12)))
    n = comp_per_year * months / 12
    return int(round(p * (1 + rbps / 10000 / comp_per_year) ** n))


def rate_text(rbps):
    s = R.randrange(5)
    v = rbps / 100
    return ['%.2f%% p.a.' % v, '%.2f%%' % v, '%s%% per annum' % (
        ('%.2f' % v).rstrip('0').rstrip('.')), '%.2f %% p.a.' % v,
        '%.2f%% (annualised)' % v][s]


def tenure_text(months):
    y, m = divmod(months, 12)
    return R.choice(['%d months' % months, '%d Year(s) %d Month(s)' % (y, m),
                     '%dY %dM 0D' % (y, m), '%d days' % (months * 365 // 12)])


def dep_case(b, kind, facts, prose, one, subjects, exp, ev, intro, outro,
             tags, recv, kind_alt=None, layout=None):
    p = person()
    layout = layout or choose_layout()
    sig = ['Regards,', b['display']]
    rich = R.random() < .45
    if rich:
        if b['country'] == 'AE':
            sig += ['Call 600 5%s or +971 4 %s %s' % (digits(5), digits(3),
                                                     digits(4)),
                    'Licensed by the Central Bank of the UAE. Swift %s' % (
                        ''.join(R.choice(string.ascii_uppercase) for _ in
                                range(8)))]
        else:
            sig += ['Phone banking 1800 %s %s' % (digits(3), digits(4)),
                    'Deposits up to Rs. 5 lakh are insured by DICGC.',
                    'CIN L65%s%s%dPLC%s' % (digits(3), R.choice(['MH',
                                                                 'KA', 'TN']),
                                             R.choice([1994, 1995, 2005]),
                                             digits(6))]
    body = render(layout, p, intro, facts, outro, sig, prose=prose,
                  oneliner=one)
    mods = []
    if layout != 'oneliner':
        r = R.random()
        if r < .10 and b['country'] == 'AE':
            body = first_line(body, R.choice(ARABIC_FIRST))
            mods.append('arabic_first')
        elif r < .14 and b['country'] == 'IN':
            body = first_line(body, R.choice(HINDI_FIRST))
            mods.append('hindi_first')
    frm = bsender(b)
    subj = R.choice(subjects)
    sent = '%s at %02d:%02d' % (fd(recv, 'Day, d Month y'),
                                R.randrange(7, 22), R.randrange(60))
    r = R.random()
    if layout != 'oneliner' and r < .10:
        frm, subj, body = forward(frm, subj, sent, body, p)
        mods.append('forwarded')
    elif layout in ('text_kv', 'prose') and r < .16:
        frm, subj, body = quoted(frm, subj, sent, body, p)
        mods.append('quoted_reply')
    if rich:
        mods.append('sig_numbers')
    e = dict(exp)
    e['kind'] = kind
    if kind_alt:
        e['kind_alt'] = kind_alt
    e['bank'] = b['name']
    e['bank_aliases'] = b['aliases']
    e['country'] = b['country']
    fin = finish(e, ev, body)
    return dict(from_=frm, subject=subj, body=body,
                received_at='%sT%02d:%02d:00+04:00' % (
                    iso(recv), R.randrange(6, 23), R.randrange(60)),
                expect=fin, tags=tags + [layout] + mods)


def dep_variant(b):
    """Returns (currency, product words, tag)."""
    if b['country'] == 'AE':
        if b['islamic']:
            return R.choice([('AED', 'Wakala Deposit', 'wakala'),
                             ('AED', 'Mudaraba Term Investment', 'mudaraba'),
                             ('AED', 'Islamic Term Deposit', 'islamic_td'),
                             ('USD', 'Wakala Deposit', 'wakala_usd')])
        return R.choice([('AED', 'Fixed Deposit', 'fd'), ('AED', 'Term '
                                                          'Deposit', 'td'),
                         ('AED', 'Fixed Deposit', 'fd'),
                         ('USD', 'Time Deposit', 'usd_td')])
    return R.choice([('INR', 'Fixed Deposit', 'fd'),
                     ('INR', 'Tax Saver Fixed Deposit', 'tax_saver'),
                     ('INR', 'NRE Fixed Deposit', 'nre'),
                     ('INR', 'NRO Term Deposit', 'nro'),
                     ('INR', 'Cumulative Term Deposit', 'cumulative'),
                     ('INR', 'Fixed Deposit (Quarterly Interest Payout)',
                      'quarterly_payout'),
                     ('USD', 'FCNR(B) Deposit', 'fcnr'),
                     ('INR', 'Senior Citizen Fixed Deposit', 'senior'),
                     ('INR', 'Fixed Deposit', 'fd')])


def d_opened(renewed=False):
    b = R.choice(BANKS)
    cur, prod, vt = dep_variant(b)
    recv = rdate()
    start = plus(recv, -R.randrange(0, 3))
    months = 60 if vt == 'tax_saver' else R.choice([3, 6, 12, 13, 15, 18, 24,
                                                     36, 12, 12])
    mat = plus_months(start, months)
    p = dep_principal(cur)
    if vt == 'tax_saver':
        p = min(p, 15000000)
    rate = dep_rate(cur)
    payout = vt == 'quarterly_payout'
    comp = 0 if b['islamic'] or cur in ('AED', 'USD') else 4
    mv = p if payout else mat_value(p, rate, months, comp)
    no = fd_no(b)
    nref = R.choice([no, no, masked(no), 'XXXX' + no[-4:]])
    p_t, mv_t = money(p, cur), money(mv, cur)
    st_t, mat_t = fd(start), fd(mat)
    r_t = rate_text(rate)
    rate_lbl = 'Expected profit rate' if b['islamic'] else R.choice([
        'Rate of interest', 'Interest rate', 'ROI', 'Rate'])
    show_mv = R.random() < .75
    facts = [('Deposit number' if not b['islamic'] else 'Deposit reference',
              nref), ('Product', prod), ('Principal amount' if not renewed
                                         else 'Renewed amount', p_t),
             (rate_lbl, r_t), ('Value date' if not renewed else
                               'Renewal date', st_t),
             ('Maturity date', mat_t), ('Tenure', tenure_text(months))]
    if show_mv:
        facts.append(('Maturity amount' if not b['islamic'] else
                      'Expected maturity amount', mv_t))
    if payout:
        facts.append(('Interest payout', 'Quarterly to account XXXX%s' %
                      digits(4)))
    if R.random() < .4:
        facts.insert(0, ('Customer ID', digits(R.choice([8, 9]))))
    if R.random() < .35:
        facts.append(('Debited from', 'savings account XXXXXX%s' % digits(4)))
    if vt == 'tax_saver':
        facts.append(('Lock-in', '5 years, eligible under section 80C'))
    if vt == 'senior':
        facts.append(('Includes', 'additional 0.50% for senior citizens'))
    if R.random() < .3:
        facts.append(('Nominee', person()))
    if cur == 'INR' and R.random() < .3:
        facts.append(('TDS', 'Applicable as per income tax rules (10%)'))
    if R.random() < .3:
        facts.append(('Maturity instruction', R.choice([
            'Auto renew principal and interest', 'Credit to account',
            'Renew principal, pay interest'])))
    if renewed:
        prose = ('Your {prod} {no} has been renewed on {st} for {ten} at '
                 '{r}. Renewed amount {p}; it now matures on {mat}{mvs}.')
    else:
        prose = R.choice([
            'Your {prod} of {p} has been booked successfully on {st} at {r}. '
            'Deposit number {no} matures on {mat}{mvs}.',
            'Thank you for opening a {prod} with us. Deposit {no}: amount '
            '{p}, rate {r}, value date {st}, maturity date {mat}{mvs}.',
        ])
    prose = prose.format(prod=prod, no=nref, st=st_t, ten=tenure_text(months),
                         r=r_t, p=p_t, mat=mat_t,
                         mvs=(' with a maturity amount of %s' % mv_t) if
                         show_mv else '')
    one = ('%s %s %s %s at %s, matures %s.' % (
        prod, nref, 'renewed for' if renewed else 'opened for', p_t, r_t,
        mat_t))
    if renewed:
        subjects = ['Your deposit has been renewed', 'Renewal advice for '
                    'deposit %s' % nref, 'Term deposit renewal confirmation',
                    'FD renewed successfully']
    else:
        subjects = ['Your %s is booked' % prod, 'Deposit confirmation advice',
                    'Fixed Deposit opened successfully', 'e-Advice: new term '
                    'deposit %s' % nref, 'Congratulations on your new deposit']
    exp = dict(currency=cur, principal_minor=p, rate_bps=rate,
               start_on=iso(start), matures_on=iso(mat),
               maturity_amount_minor=mv, last4=last4(nref))
    ev = dict(principal_minor=p_t, rate_bps=r_t, start_on=st_t,
              matures_on=mat_t, maturity_amount_minor=mv_t, last4=nref)
    if not show_mv:
        ev['maturity_amount_minor'] = '\x00never'
    return dep_case(b, 'renewed' if renewed else 'opened', facts, prose, one,
                    subjects, exp, ev, 'Please find the details of your '
                    'deposit below.', 'This is a system generated advice and '
                    'needs no signature.', ['renewed' if renewed else
                                            'opened', vt], recv)


def d_matured():
    b = R.choice(BANKS)
    cur, prod, vt = dep_variant(b)
    recv = rdate()
    mat = plus(recv, -R.randrange(0, 3))
    months = R.choice([6, 12, 12, 24, 36])
    start = plus_months(mat, -months)
    p = dep_principal(cur)
    rate = dep_rate(cur)
    mv = mat_value(p, rate, months, 0 if cur != 'INR' else 4)
    no = fd_no(b)
    nref = R.choice([no, masked(no), 'XXXX' + no[-4:]])
    acct = digits(4)
    p_t, mv_t, mat_t, st_t = money(p, cur), money(mv, cur), fd(mat), fd(start)
    show_rate = R.random() < .5
    show_start = R.random() < .5
    facts = [('Deposit number', nref), ('Principal', p_t),
             ('Maturity date', mat_t), ('Maturity amount', mv_t),
             ('Credited to', 'account ending %s' % acct)]
    if show_rate:
        facts.insert(2, ('Rate', rate_text(rate)))
    if show_start:
        facts.insert(1, ('Deposit date', st_t))
    if cur == 'INR' and R.random() < .4:
        tds = (mv - p) // 10
        facts.append(('TDS deducted', money(tds, cur)))
    r_fact = [f for f in facts if f[0] == 'Rate']
    prose = ('Your {prod} {no} has matured on {mat}. The maturity proceeds of '
             '{mv} (principal {p}) have been credited to your account ending '
             '{a}.').format(prod=prod, no=nref, mat=mat_t, mv=mv_t, p=p_t,
                            a=acct)
    one = 'Deposit %s matured on %s. %s credited to a/c ending %s.' % (
        nref, mat_t, mv_t, acct)
    subjects = ['Your deposit has matured', 'Maturity proceeds credited',
                'Term deposit maturity advice', 'FD %s matured' % nref]
    exp = dict(currency=cur, principal_minor=p, matures_on=iso(mat),
               maturity_amount_minor=mv, last4=last4(nref))
    ev = dict(principal_minor=p_t, matures_on=mat_t,
              maturity_amount_minor=mv_t, last4=nref)
    if show_rate:
        exp['rate_bps'] = rate
        ev['rate_bps'] = r_fact[0][1]
    if show_start:
        exp['start_on'] = iso(start)
        ev['start_on'] = st_t
    return dep_case(b, 'matured', facts, prose, one, subjects, exp, ev,
                    'Your deposit has reached maturity.', 'Thank you for '
                    'banking with us.', ['matured', vt], recv)


def d_closed():
    b = R.choice(BANKS)
    cur, prod, vt = dep_variant(b)
    if vt == 'tax_saver':
        prod, vt = 'Fixed Deposit', 'fd'
    recv = rdate()
    start = plus(recv, -R.randrange(60, 300))
    p = dep_principal(cur)
    rate = dep_rate(cur)
    payout = p + p * rate // 10000 // 3
    no = fd_no(b)
    nref = R.choice([no, masked(no)])
    p_t, st_t, po_t = money(p, cur), fd(start), money(payout, cur)
    show_start = R.random() < .6
    facts = [('Deposit number', nref), ('Principal', p_t),
             ('Closure date', fd(recv)), ('Amount paid out', po_t),
             ('Premature closure penalty', R.choice(['1.00%', '0.50%',
                                                     'Nil']))]
    if show_start:
        facts.insert(2, ('Date of deposit', st_t))
    prose = ('As requested, your {prod} {no} of {p} has been closed before '
             'maturity on {c}. {po} has been credited to your account after '
             'adjusting the premature withdrawal penalty.').format(
        prod=prod, no=nref, p=p_t, c=fd(recv), po=po_t)
    one = 'Deposit %s closed prematurely. %s credited to your account.' % (
        nref, po_t)
    subjects = ['Premature closure of your deposit', 'Deposit closed '
                'successfully', 'Confirmation: term deposit withdrawal',
                'Your FD has been closed']
    exp = dict(currency=cur, principal_minor=p, last4=last4(nref))
    ev = dict(principal_minor=p_t, last4=nref)
    if show_start:
        exp['start_on'] = iso(start)
        ev['start_on'] = st_t
    return dep_case(b, 'closed', facts, prose, one, subjects, exp, ev,
                    'Your closure request has been processed.',
                    'Interest is paid at the applicable rate for the period '
                    'run, less penalty.', ['closed', vt], recv)


def d_renewal_notice():
    b = R.choice(BANKS)
    cur, prod, vt = dep_variant(b)
    recv = rdate()
    mat = plus(recv, R.randrange(5, 30))
    p = dep_principal(cur)
    no = fd_no(b)
    nref = R.choice([no, masked(no), 'XXXX' + no[-4:]])
    p_t, mat_t = money(p, cur), fd(mat)
    facts = [('Deposit number', nref), ('Deposit amount', p_t),
             ('Maturity date', mat_t), ('Maturity instruction',
                                         'Auto renewal for the same tenure')]
    prose = ('Your {prod} {no} of {p} will mature on {mat}. As per your '
             'standing instruction it will be renewed automatically for the '
             'same period at the rate prevailing on that day. To change this, '
             'visit online banking before the maturity date.').format(
        prod=prod, no=nref, p=p_t, mat=mat_t)
    one = 'Your deposit %s of %s matures on %s and will be auto renewed.' % (
        nref, p_t, mat_t)
    subjects = ['Your deposit matures soon', 'Upcoming auto renewal of '
                'deposit %s' % nref, 'Maturity intimation',
                'Reminder: deposit maturity on %s' % fd(mat, 'd Mon y')]
    exp = dict(currency=cur, principal_minor=p, matures_on=iso(mat),
               last4=last4(nref))
    ev = dict(principal_minor=p_t, matures_on=mat_t, last4=nref)
    return dep_case(b, 'renewed', facts, prose, one, subjects, exp, ev,
                    'Your deposit is approaching maturity.', 'No action is '
                    'needed if you want it renewed.', ['renewal_notice', vt],
                    recv, kind_alt='matured')


def gen_deposit():
    out = ([d_opened() for _ in range(30)] +
           [d_opened(renewed=True) for _ in range(16)] +
           [d_matured() for _ in range(14)] +
           [d_closed() for _ in range(10)] +
           [d_renewal_notice() for _ in range(10)])
    R.shuffle(out)
    cases = []
    for n, c in enumerate(out, 1):
        src = 'renewal_notice' if 'renewal_notice' in c['tags'] else \
            c['expect']['kind']
        cases.append(dict(id='dep4-%03d' % n, source=src, tags=c['tags'],
                          **{'from': c['from_']}, subject=c['subject'],
                          body=c['body'], received_at=c['received_at'],
                          expect=c['expect']))
    return cases


def neg_dep(cls, frm, subject, body):
    return dict(source='neg_' + cls, tags=[cls], **{'from': frm},
                subject=subject, body=body,
                received_at='%sT09:%02d:00+04:00' % (iso(rdate()),
                                                     R.randrange(60)),
                expect=None)


def gen_deposit_negatives():
    out = []
    for _ in range(5):  # rate promotions
        b = R.choice(BANKS)
        cur = 'INR' if b['country'] == 'IN' else 'AED'
        out.append(neg_dep('rate_promo', bsender(b), R.choice([
            'Earn up to %s on fixed deposits' % rate_text(dep_rate(cur)),
            'Special 444 day FD rate, book today',
            'New: higher term deposit rates']),
            '%s\n\nBook a Fixed Deposit of %s or more for 444 days and earn '
            '%s. Senior citizens get 0.50%% extra. Offer valid till %s. '
            'Book in 2 clicks in the app.' % (
                greeting(person()), money(dep_principal(cur), cur),
                rate_text(dep_rate(cur)), fd(rdate()))))
    for _ in range(4):  # interest credit notices
        b = R.choice(BANKS)
        cur = 'INR' if b['country'] == 'IN' else 'AED'
        no = fd_no(b)
        out.append(neg_dep('interest_credit', bsender(b), 'Interest credited '
                           'to your account', 'Dear Customer, interest of %s '
                           'on your deposit XXXX%s has been credited to your '
                           'account XXXX%s on %s.' % (
                               money(R.randrange(500, 30000) * 100, cur),
                               no[-4:], digits(4), fd(rdate()))))
    for _ in range(3):  # TDS certificates
        b = R.choice([x for x in BANKS if x['country'] == 'IN'])
        out.append(neg_dep('tds_certificate', bsender(b), 'Form 16A for '
                           'quarter ending %s' % fd(rdate(), 'd Mon y'),
                           'Please find attached the TDS certificate (Form '
                           '16A) for interest paid on your term deposits. '
                           'Total interest %s, TDS deducted %s. PAN: '
                           'XXXXX%sX.' % (money(R.randrange(10000, 90000) *
                                                100, 'INR'),
                                          money(R.randrange(1000, 9000) * 100,
                                                'INR'), digits(4))))
    for _ in range(5):  # recurring deposits
        b = R.choice(BANKS)
        cur = 'INR' if b['country'] == 'IN' else 'AED'
        no = fd_no(b)
        st = rdate()
        out.append(neg_dep('recurring_deposit', bsender(b), R.choice([
            'Recurring Deposit opened', 'RD instalment paid',
            'Your recurring deposit has matured']),
            '%s\n\nRecurring Deposit account %s\nMonthly instalment %s\n'
            'Rate of interest %s\nStart date %s\nMaturity date %s\nMaturity '
            'amount %s\n\nInstalments will be debited on the 5th of every '
            'month.' % (greeting(person()), no,
                        money(R.randrange(20, 250) * 10000, cur),
                        rate_text(dep_rate(cur)), fd(st),
                        fd(plus_months(st, 24)),
                        money(R.randrange(300, 2000) * 10000, cur))))
    for _ in range(2):  # 15G/15H reminders
        b = R.choice([x for x in BANKS if x['country'] == 'IN'])
        out.append(neg_dep('form15g', bsender(b), 'Submit Form 15G/15H',
                           'Submit Form 15G/15H for FY 2027-28 before %s to '
                           'avoid TDS on your deposit interest above %s.' % (
                               fd(rdate()), money(4000000, 'INR'))))
    for _ in range(3):  # booking failed / OTP
        b = R.choice(BANKS)
        cur = 'INR' if b['country'] == 'IN' else 'AED'
        out.append(neg_dep('booking_failed', bsender(b), 'Fixed deposit '
                           'request not completed', 'Your request to open a '
                           'fixed deposit of %s could not be completed due to '
                           'insufficient balance. No amount was debited. '
                           'Reference %s.' % (money(dep_principal(cur), cur),
                                              digits(10))))
    for _ in range(2):
        b = R.choice(BANKS)
        out.append(neg_dep('otp', bsender(b), 'OTP for deposit booking',
                           '%s is the OTP to book your fixed deposit of %s. '
                           'Never share it.' % (digits(6), money(
                               dep_principal('AED'), 'AED'))))
    for _ in range(2):  # loan against FD
        b = R.choice(BANKS)
        cur = 'INR' if b['country'] == 'IN' else 'AED'
        out.append(neg_dep('loan_against_fd', bsender(b), 'Instant loan '
                           'against your FD', 'Get up to 90%% of your deposit '
                           'value as an overdraft at just 1%% over your FD '
                           'rate. Your deposit XXXX%s of %s is eligible.' % (
                               digits(4), money(dep_principal(cur), cur))))
    for _ in range(3):  # account statement / consolidated statement
        b = R.choice(BANKS)
        cur = 'INR' if b['country'] == 'IN' else 'AED'
        out.append(neg_dep('statement', bsender(b), 'Your consolidated '
                           'statement for %s' % R.choice(MONTHS),
                           'Summary of your relationship as on %s\nSavings '
                           'account XXXX%s balance %s\nFixed deposits (3) '
                           'total %s\nLoans: none\n\nThe detailed statement is'
                           ' attached as a password protected PDF.' % (
                               fd(rdate()), digits(4),
                               money(R.randrange(1000, 90000) * 100, cur),
                               money(dep_principal(cur) * 3, cur))))
    for _ in range(2):  # rates revised table
        b = R.choice(BANKS)
        cur = 'INR' if b['country'] == 'IN' else 'AED'
        out.append(neg_dep('rate_revision', bsender(b), 'Revision in term '
                           'deposit rates', 'With effect from %s the rates on '
                           'term deposits are revised:\n7 to 45 days  %s\n1 '
                           'year  %s\n2 years  %s\nExisting deposits are not '
                           'affected.' % (fd(rdate()), rate_text(300),
                                          rate_text(dep_rate(cur)),
                                          rate_text(dep_rate(cur)))))
    for _ in range(2):  # bonds / NCD allotment
        out.append(neg_dep('bond_allotment', 'Sample Securities <ipo@sample'
                           'sec.example>', 'NCD allotment confirmation',
                           'You have been allotted 50 NCDs of Demo Finance '
                           'Ltd at face value %s, coupon 9.25%% p.a., maturity '
                           'date %s. Allotment date %s.' % (
                               money(100000, 'INR'), fd(rdate(dt.date(2029, 1,
                                                                      1))),
                               fd(rdate()))))
    for _ in range(2):  # nominee / KYC / lien
        b = R.choice(BANKS)
        out.append(neg_dep('lien_marked', bsender(b), 'Lien marked on your '
                           'deposit', 'A lien has been marked on your deposit '
                           'XXXX%s towards your secured credit card. The '
                           'deposit continues to earn interest.' % digits(4)))
    for _ in range(2):  # maturity instruction changed (service request)
        b = R.choice(BANKS)
        out.append(neg_dep('instruction_change', bsender(b), 'Service request '
                           'completed', 'Your request SR%s to change the '
                           'maturity instruction of deposit XXXX%s to "credit '
                           'to account" is completed.' % (digits(8),
                                                          digits(4))))
    for _ in range(2):  # NBFC corporate FD advertisement
        out.append(neg_dep('corporate_fd_ad', 'Sample Finance <invest@sample'
                           'finance.example>', 'Earn 8.85%% on Sample Finance'
                           ' FD', 'Rated AAA. 8.85%% p.a. for 36 months, '
                           'minimum %s. Open online by %s.' % (
                               money(500000, 'INR'), fd(rdate()))))
    for _ in range(1):  # salary credit
        b = R.choice(BANKS)
        out.append(neg_dep('salary', bsender(b), 'Salary credited',
                           'Your account XXXX%s is credited with %s on %s by '
                           'SAMPLE TRADING LLC. Available balance %s.' % (
                               digits(4), money(1850000, 'AED'),
                               fd(rdate()), money(2312050, 'AED'))))
    return out


# ---------------------------------------------------------------- CAS

def luhn_isin(body11):
    vals = ''.join(str(int(ch, 36)) for ch in body11)
    total = 0
    for k, ch in enumerate(reversed(vals)):
        d = int(ch)
        if k % 2 == 0:
            d *= 2
        total += d // 10 + d % 10
    return body11 + str((10 - total % 10) % 10)


def isin(prefix, kind='debt'):
    al = string.ascii_uppercase + string.digits
    if prefix == 'INE':
        code = '01' if kind == 'eq' else R.choice(['07', '08'])
        b = 'INE' + ''.join(R.choice(al) for _ in range(3)) + \
            R.choice(string.ascii_uppercase) + code + \
            ''.join(R.choice(al) for _ in range(2))
    elif prefix in ('IN0', 'SGB'):
        b = 'IN0020' + digits(5)
    elif prefix == 'SDL':
        b = 'IN' + R.choice(['15', '22', '33']) + '20' + digits(5)
    else:
        b = 'INF' + ''.join(R.choice(al) for _ in range(3)) + \
            R.choice(string.ascii_uppercase) + '01' + ''.join(
                R.choice(al) for _ in range(2))
    return luhn_isin(b[:11])


def cm(minor, grouping='in'):
    return amt(minor, grouping)


def gen_cas():
    docs = []

    # 1. NSDL: section per asset class, values with Indian grouping.
    sd = dt.date(2026, 12, 31)
    hold, lines = [], [
        'NATIONAL SECURITIES DEPOSITORY LIMITED',
        'CONSOLIDATED ACCOUNT STATEMENT (CAS) FOR DECEMBER 2026',
        'Statement period 01-Dec-2026 to 31-Dec-2026',
        'MR. DEMO HOLDER  PAN: XXXXX9876X', '',
        'NSDL Demat Account  DP: DEMO STOCKBROKING PRIVATE LIMITED  '
        'DP ID IN30%s  Client ID %s' % (digits(4), digits(8)), '',
        'EQUITIES', 'ISIN | Company | Face Value | Shares | Price | Value (Rs.)']
    eq = 0
    for nm in ['SAMPLE POLYMERS LTD', 'DEMO CEMENT LTD']:
        q, px = R.randrange(10, 300), R.randrange(150, 3000) * 100
        lines.append('%s | %s | 10.00 | %d | %s | %s' % (isin('INE', 'eq'), nm, q,
                                                         cm(px), cm(px * q)))
        eq += 1
    lines += ['', 'BONDS AND DEBENTURES',
              'ISIN | Issuer / Description | Coupon (%) | Maturity | '
              'Face Value (Rs.) | Quantity | Market Price (Rs.) | Value (Rs.)']
    for nm, cp, mat, fv, n in [
            ('TRIAL HOUSING FINANCE LTD SR B NCD', 905, dt.date(2029, 4, 18),
             100000, 30),
            ('DEMO INFRASTRUCTURE LTD 8.70% SEC NCD', 870,
             dt.date(2031, 10, 2), 1000000, 4)]:
        i = isin('INE')
        px = fv + R.randrange(-20, 30) * (fv // 1000)
        lines.append('%s | %s | %.2f | %s | %s | %d | %s | %s' % (
            i, nm, cp / 100, fd(mat, 'd-Mon-y'), cm(fv), n, cm(px),
            cm(px * n)))
        hold.append(dict(isin=i, security='corporateBond', units=n,
                         value_minor=px * n, coupon_bps=cp,
                         matures_on=iso(mat), face_value_minor=fv))
    i = isin('SDL')
    lines += ['', 'STATE DEVELOPMENT LOANS / GOVERNMENT SECURITIES',
              'ISIN | Security | Coupon (%) | Maturity | Face Value (Rs.) | '
              'Quantity | Market Price (Rs.) | Value (Rs.)',
              '%s | MAHARASHTRA SDL 7.45%% 2034 | 7.45 | 20-Mar-2034 | 100.00 '
              '| 300 | 100.85 | %s' % (i, cm(10085 * 300))]
    hold.append(dict(isin=i, security='government', units=300,
                     value_minor=10085 * 300, coupon_bps=745,
                     matures_on='2034-03-20', face_value_minor=10000))
    lines += ['', 'MUTUAL FUNDS (DEMAT)', 'ISIN | Scheme | Units | NAV | '
              'Value (Rs.)',
              '%s | SAMPLE GILT FUND DIRECT GROWTH | 812.440 | 61.2345 | %s'
              % (isin('INF'), cm(4974994)), '',
              'Total Portfolio Value Rs. %s' % cm(R.randrange(10 ** 7, 10 **
                                                              8))]
    docs.append(dict(id='cas4_01_nsdl_pipe_sections', depository='nsdl',
                     statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, equities=eq, funds=1,
                     tags=['nsdl', 'pipes', 'sdl', 'gilt_fund_skipped']))

    # 2. CDSL: one holding table, descriptions carry coupon and maturity.
    sd = dt.date(2026, 11, 30)
    hold, eq = [], 0
    lines = ['CDSL - Central Depository Services (India) Limited',
             'Consolidated Account Statement',
             'CAS ID: CS%s   Period: 01-11-2026 to 30-11-2026' % digits(8),
             'BO ID: 12%s   DP: SAMPLE CAPITAL SERVICES LTD' % digits(14), '',
             'HOLDING STATEMENT AS ON 30-11-2026',
             'ISIN          Security Description                              '
             'Curr. Bal    Free Bal     Rate         Value (₹)']
    for _ in range(2):
        q, px = R.randrange(20, 400), R.randrange(100, 2500) * 100
        lines.append('%s  DEMO PHARMA LTD EQUITY SHARES FV RS 1        '
                     '%d.000    %d.000    %s    %s' % (isin('INE', 'eq'), q, q,
                                                       cm(px, 'w'),
                                                       cm(px * q, 'w')))
        eq += 1
    for cp_t, cp, mat, fv in [('9.60%', 960, dt.date(2028, 6, 30), 100000),
                              ('10.25%', 1025, dt.date(2027, 12, 15), 100000)]:
        i = isin('INE')
        q = R.choice([15, 40, 75])
        px = fv + R.randrange(-10, 20) * 100
        lines.append('%s  SAMPLE MICROFIN LTD %s NCD %s FV 1000   '
                     '%d.000    %d.000    %s    %s' % (
                         i, cp_t, fd(mat, 'dMONy'), q, q, cm(px, 'w'),
                         cm(px * q, 'w')))
        hold.append(dict(isin=i, security='corporateBond', units=q,
                         value_minor=px * q, coupon_bps=cp,
                         matures_on=iso(mat), face_value_minor=fv))
    i = isin('SGB')
    lines.append('%s  SGB 2.50%% MAR 2032 SERIES IV                     '
                 '12.000    12.000    7,845.00    94,140.00' % i)
    hold.append(dict(isin=i, security='goldBond', units=12,
                     value_minor=9414000, coupon_bps=250, maturity_year=2032))
    lines += ['', 'Portfolio Value: ₹ %s' % cm(R.randrange(10 ** 7, 10 ** 8),
                                               'w')]
    docs.append(dict(id='cas4_02_cdsl_desc_coupon', depository='cdsl',
                     statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, equities=eq, funds=0,
                     tags=['cdsl', 'fixed_width', 'name_coupon_maturity',
                           'sgb_year_only']))

    # 3. NSDL space separated with T-bill, zero coupon and two accounts.
    sd = dt.date(2026, 10, 31)
    hold = []
    i_z, i_t, i_c = isin('INE'), isin('IN0'), isin('INE')
    lines = ['NSDL Consolidated Account Statement',
             'Holdings as on 31-Oct-2026', '',
             'Account 1  NSDL  DP ID IN30%s  Client ID %s' % (digits(4),
                                                             digits(8)),
             'Corporate Bonds',
             'ISIN  Name  Coupon  Maturity  Face Value  Qty  Price  Value',
             '%s  DEMO CAPITAL LTD ZERO COUPON BOND  0.00  12-08-2028  '
             '1,00,000.00  3  86,410.00  2,59,230.00' % i_z,
             '%s  EXAMPLE NBFC LTD 9.35 NCD  9.35  01-02-2030  1,000.00  60  '
             '1,004.10  60,246.00' % i_c, '',
             'Account 2  NSDL  DP ID IN30%s  Client ID %s' % (digits(4),
                                                             digits(8)),
             'Corporate Bonds',
             'ISIN  Name  Coupon  Maturity  Face Value  Qty  Price  Value',
             '%s  EXAMPLE NBFC LTD 9.35 NCD  9.35  01-02-2030  1,000.00  40  '
             '1,004.10  40,164.00' % i_c, '',
             'Government Securities',
             'ISIN  Name  Coupon  Maturity  Face Value  Qty  Price  Value',
             '%s  182 DAY T-BILL 2027  0.00  29-04-2027  100.00  1000  97.12  '
             '97,120.00' % i_t, '', 'Grand Total  4,56,760.00']
    hold += [dict(isin=i_z, security='corporateBond', units=3,
                  value_minor=25923000, coupon_bps=0, matures_on='2028-08-12',
                  face_value_minor=10000000),
             dict(isin=i_c, security='corporateBond', units=100,
                  value_minor=10041000, coupon_bps=935,
                  matures_on='2030-02-01', face_value_minor=100000),
             dict(isin=i_t, security='government', units=1000,
                  value_minor=9712000, coupon_bps=0, matures_on='2027-04-29',
                  face_value_minor=10000)]
    docs.append(dict(id='cas4_03_nsdl_two_accounts_zero', depository='nsdl',
                     statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, equities=0, funds=0,
                     tags=['nsdl', 'merge_same_isin', 'zero_coupon',
                           'tbill']))

    # 4. CDSL with a page break and repeated header, perpetual bond.
    sd = dt.date(2026, 9, 30)
    i_p, i_g = isin('INE'), isin('IN0')
    lines = ['CDSL CONSOLIDATED ACCOUNT STATEMENT',
             'Statement for the period 01-09-2026 to 30-09-2026', '',
             'HOLDING STATEMENT AS ON 30-09-2026',
             'ISIN | Security | Current Bal | Free Bal | Market Price | '
             'Value (INR)',
             '%s | DEMO BANK LTD 9.10%% PERP AT1 BONDS FV 1 CR | 1.000 | '
             '1.000 | 1,00,40,000.00 | 1,00,40,000.00' % i_p,
             '--- Page 1 of 2 ---', '',
             'ISIN | Security | Current Bal | Free Bal | Market Price | '
             'Value (INR)',
             '%s | GOI 7.10%% 18 APR 2029 GSEC | 500.000 | 500.000 | 101.20 '
             '| 50,600.00' % i_g, '',
             'MUTUAL FUND UNITS HELD AS ON 30-09-2026',
             'Scheme Name | ISIN | Folio | Units | NAV | Value',
             'SAMPLE BANKING AND PSU DEBT FUND GROWTH | %s | %s | 2,001.000 | '
             '22.4100 | 44,842.41' % (isin('INF'), digits(9))]
    hold = [dict(isin=i_p, security='corporateBond', units=1,
                 value_minor=1004000000, coupon_bps=910, perpetual=True,
                 face_value_minor=1000000000),
            dict(isin=i_g, security='government', units=500,
                 value_minor=5060000, coupon_bps=710,
                 matures_on='2029-04-18')]
    docs.append(dict(id='cas4_04_cdsl_perpetual_pagebreak', depository='cdsl',
                     statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, equities=0, funds=1,
                     tags=['cdsl', 'pipes', 'perpetual', 'page_break',
                           'debt_fund_skipped']))

    # 5. NSDL tabular with wrapped issuer name and gold bond with full date.
    sd = dt.date(2027, 1, 31)
    i_w, i_s = isin('INE'), isin('SGB')
    lines = ['NSDL e-CAS', 'Consolidated Account Statement as on 31/01/2027',
             '', 'Debt Securities',
             'ISIN          Description                         Coupon   '
             'Maturity     FV          Units   Market Value',
             '%s  TRIAL RURAL ELECTRIFICATION CORP LTD        7.55%%    '
             '15/09/2035   1,000.00    250     2,52,375.00' % i_w,
             '              SERIES 2025 TAXABLE BONDS',
             '%s  SOVEREIGN GOLD BOND 2.50%% SR II 2026-27    2.50%%    '
             '10/11/2034   -           20      1,62,400.00' % i_s, '',
             'Equity', 'ISIN          Company                Qty     Value',
             '%s  SAMPLE AUTO LTD        15      44,250.00' % isin('INE', 'eq'), '',
             'Total  4,59,025.00']
    hold = [dict(isin=i_w, security='corporateBond', units=250,
                 value_minor=25237500, coupon_bps=755,
                 matures_on='2035-09-15', face_value_minor=100000),
            dict(isin=i_s, security='goldBond', units=20,
                 value_minor=16240000, coupon_bps=250,
                 matures_on='2034-11-10')]
    docs.append(dict(id='cas4_05_nsdl_wrapped_sgb', depository='nsdl',
                     statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, equities=1, funds=0,
                     tags=['nsdl', 'fixed_width', 'wrapped_name',
                           'sgb_full_date']))

    # 6. negative: equity and mutual funds only, debt-sounding scheme names.
    lines = ['Central Depository Services (India) Limited',
             'CONSOLIDATED ACCOUNT STATEMENT',
             'HOLDING STATEMENT AS ON 31-12-2026',
             'ISIN | Security | Current Bal | Value (INR)',
             '%s | SAMPLE BOND HOLDINGS LTD EQUITY | 120.000 | 18,240.00' %
             isin('INE', 'eq'), '',
             'MUTUAL FUND UNITS HELD AS ON 31-12-2026',
             'Scheme Name | ISIN | Folio | Units | NAV | Value',
             'SAMPLE CORPORATE BOND FUND DIRECT GROWTH | %s | %s | 1,500.000 '
             '| 31.0500 | 46,575.00' % (isin('INF'), digits(9)),
             'SAMPLE GILT 2033 TARGET MATURITY INDEX FUND | %s | %s | '
             '3,000.000 | 11.2200 | 33,660.00' % (isin('INF'), digits(9))]
    docs.append(dict(id='cas4_06_negative_eq_mf_only', depository='cdsl',
                     statement_date='2026-12-31', text='\n'.join(lines),
                     holdings=[], equities=1, funds=2,
                     tags=['negative', 'equity_and_mf_only',
                           'bond_word_in_names']))
    return docs


# ---------------------------------------------------------------- main

# Label errors found when the first run's misses were reviewed (labels only;
# the mail text is unchanged). Applied after ids are assigned.
LABEL_FIXES = {
    # Standard Chartered runs in both countries; this mail (sender sc.com,
    # no UAE word) never says which, so country is not labelled.
    'dep4-013': {'drop': ['country']},
}


def apply_label_fixes(cases):
    for c in cases:
        fix = LABEL_FIXES.get(c['id'])
        if fix and c['expect']:
            for k in fix.get('drop', []):
                c['expect'].pop(k, None)
    return cases


def number(cases, prefix):
    for n, c in enumerate(cases, 1):
        c['id'] = '%s-%03d' % (prefix, n)
    return cases


def main():
    os.makedirs(os.path.join(ROOT, 'cas'), exist_ok=True)
    ins_pos = gen_insurance()
    ins_neg = number(gen_insurance_negatives(), 'insneg4')
    dep_pos = apply_label_fixes(gen_deposit())
    dep_neg = number(gen_deposit_negatives(), 'depneg4')
    cas = gen_cas()
    meta = dict(generator='tool/gen_fresh_heldout_4.py', seed=SEED,
                note='Fourth fresh held-out batch. Frozen before the first '
                     'run. Do not tune the readers against it.')
    with open(os.path.join(ROOT, 'insurance.json'), 'w',
              encoding='utf-8') as f:
        json.dump(dict(meta=meta, cases=ins_pos + ins_neg), f,
                  ensure_ascii=False, indent=1)
    with open(os.path.join(ROOT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, cases=dep_pos + dep_neg), f,
                  ensure_ascii=False, indent=1)
    samples = []
    for d in cas:
        fn = d['id'] + '.txt'
        with open(os.path.join(ROOT, 'cas', fn), 'w', encoding='utf-8') as f:
            f.write(d['text'] + '\n')
        e = {k: v for k, v in d.items() if k != 'text'}
        e['file'] = 'cas/' + fn
        samples.append(e)
    with open(os.path.join(ROOT, 'cas_labels.json'), 'w',
              encoding='utf-8') as f:
        json.dump(dict(meta=meta, samples=samples), f, ensure_ascii=False,
                  indent=1)
    print('insurance: %d positives, %d negatives' % (len(ins_pos),
                                                     len(ins_neg)))
    print('deposit: %d positives, %d negatives' % (len(dep_pos),
                                                   len(dep_neg)))
    print('cas: %d statements' % len(cas))


if __name__ == '__main__':
    main()
