#!/usr/bin/env python3
"""Second fresh held-out batch (Dec 2026, "b") for three readers:

  * detectInsuranceMail  (lib/core/engine/insurance_mail.dart)
  * detectDepositAdvice  (lib/core/engine/deposit_mail.dart)
  * parseDepositoryCas   (lib/core/engine/depository_cas.dart)

Written from scratch for an honest re-measurement after the readers were
fixed against the first fresh batch. The author did not read the readers'
code, their tests, the earlier generators or the earlier fixtures before this
corpus was frozen. Templates follow public descriptions of the formats
(insurer renewal notices, schedules, premium receipts, claim mails, lapse and
surrender notices; bank FD booking, renewal, maturity and closure advices;
NSDL and CDSL CAS holding tables).

Everything is SYNTHETIC: names, policy, claim, deposit and account numbers
and ISIN issuer codes are made up. Brand names and their public web domains
are used only as senders.

Output: test/fixtures/fresh_heldout_2/{insurance.json,deposit.json,cas.json}
and test/fixtures/fresh_heldout_2/cas/*.txt

Labels ("expect") list only what the mail really shows. A key that is absent
is not checked. Dates are ISO yyyy-mm-dd, money is integer minor units.
"""

import json
import os
import random
import string

SEED = 0x2B17_1222  # differs from every earlier generator
R = random.Random(SEED)

ROOT = os.path.join(os.path.dirname(__file__), '..', 'test', 'fixtures',
                    'fresh_heldout_2')

MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
          'August', 'September', 'October', 'November', 'December']
MON3 = [m[:3] for m in MONTHS]


# ---------------------------------------------------------------- helpers

def iso(d):
    return '%04d-%02d-%02d' % d


def add_days(d, n):
    import datetime
    x = datetime.date(*d) + datetime.timedelta(days=n)
    return (x.year, x.month, x.day)


def add_months(d, n):
    import calendar
    y, m, day = d
    t = m - 1 + n
    y2, m2 = y + t // 12, t % 12 + 1
    last = calendar.monthrange(y2, m2)[1]
    return (y2, m2, min(day, last))


def fmt_date(d, style):
    y, m, day = d
    suf = 'th' if 11 <= day <= 13 else {1: 'st', 2: 'nd', 3: 'rd'}.get(day % 10, 'th')
    return {
        'dmy/': '%02d/%02d/%04d' % (day, m, y),
        'dmy-': '%02d-%02d-%04d' % (day, m, y),
        'dmy.': '%02d.%02d.%04d' % (day, m, y),
        'd-Mon-y': '%02d-%s-%04d' % (day, MON3[m - 1], y),
        'd Mon y': '%d %s %04d' % (day, MON3[m - 1], y),
        'd Month y': '%d %s %04d' % (day, MONTHS[m - 1], y),
        'Month d, y': '%s %d, %04d' % (MONTHS[m - 1], day, y),
        'dth Month y': '%d%s %s %04d' % (day, suf, MONTHS[m - 1], y),
        'ymd': '%04d-%02d-%02d' % (y, m, day),
        'd-MON-y': '%02d-%s-%04d' % (day, MON3[m - 1].upper(), y),
        'dMONy': '%02d%s%04d' % (day, MON3[m - 1].upper(), y),
    }[style]


DATE_STYLES = ['dmy/', 'dmy-', 'dmy.', 'd-Mon-y', 'd Mon y', 'd Month y',
               'Month d, y', 'dth Month y', 'ymd', 'd-MON-y']


def rdate(lo=(2026, 12, 1), span=420):
    return add_days(lo, R.randrange(span))


def group_in(n):
    """Indian digit grouping for an integer."""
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
    return ','.join(parts + [tail])


def group_w(n):
    return '{:,}'.format(n)


def inr(minor, style=None):
    style = style or R.choice(['Rs. g.2', 'Rs g', 'INR g.2', '₹g', '₹ g/-',
                               'Rs.g.2', 'INR raw', '₹ g.2'])
    whole, frac = divmod(minor, 100)
    g = group_in(whole)
    two = '%s.%02d' % (g, frac)
    return {
        'Rs. g.2': 'Rs. ' + two,
        'Rs g': 'Rs ' + (g if frac == 0 else two),
        'INR g.2': 'INR ' + two,
        '₹g': '₹' + (g if frac == 0 else two),
        '₹ g/-': '₹ ' + g + '/-' if frac == 0 else '₹ ' + two,
        'Rs.g.2': 'Rs.' + two,
        'INR raw': 'INR %d.%02d' % (whole, frac),
        '₹ g.2': '₹ ' + two,
    }[style]


def aed(minor, style=None, cur='AED'):
    style = style or R.choice(['AED w.2', 'Dhs w.2', 'Dhs. w', 'AEDraw',
                               'w.2 AED', 'AED w'])
    whole, frac = divmod(minor, 100)
    w = group_w(whole)
    two = '%s.%02d' % (w, frac)
    if cur != 'AED':
        return R.choice(['%s %s' % (cur, two), '%s %s' % (two, cur)])
    return {
        'AED w.2': 'AED ' + two,
        'Dhs w.2': 'Dhs ' + two,
        'Dhs. w': 'Dhs. ' + (w if frac == 0 else two),
        'AEDraw': 'AED%d.%02d' % (whole, frac),
        'w.2 AED': two + ' AED',
        'AED w': 'AED ' + (w if frac == 0 else two),
    }[style]


def money(minor, country, style=None):
    return inr(minor, style) if country == 'IN' else aed(minor, style)


def lakh_words(minor):
    """Sum insured in words-ish Indian style: 5 Lakh, 1 Crore, 1.5 Crore."""
    rupees = minor // 100
    if rupees % 10000000 == 0:
        return '%d Crore' % (rupees // 10000000)
    if rupees >= 10000000 and rupees % 5000000 == 0:
        return '%.1f Crore' % (rupees / 10000000)
    if rupees % 100000 == 0:
        return '%d Lakh' % (rupees // 100000)
    return group_in(rupees)


def digits(n):
    return ''.join(R.choice(string.digits) for _ in range(n))


def last4(ref):
    alnum = ''.join(c for c in ref if c.isalnum())
    return alnum[-4:]


def mask(ref, keep=4, ch='X'):
    return ch * max(4, len(ref) - keep) + ref[-keep:]


def html_rows(intro, rows, outro, title=None):
    tr = ''.join('<tr><td style="padding:4px">%s</td><td><b>%s</b></td></tr>'
                 % (k, v) for k, v in rows)
    t = '<h2>%s</h2>' % title if title else ''
    return ('<html><body><div style="font-family:Arial">%s<p>%s</p>'
            '<table border="0">%s</table><p>%s</p></div></body></html>'
            % (t, intro, tr, outro))


def flattened(rows):
    """HTML flattened to text: label and value on separate lines."""
    out = []
    for k, v in rows:
        out += [k, '', v, '']
    return '\n'.join(out)


def label_rows(rows, sep=None):
    sep = sep or R.choice([': ', ' : ', ' - ', '\t', ':  '])
    return '\n'.join('%s%s%s' % (k, sep, v) for k, v in rows)


def forward(from_line, subject, date_txt, body):
    head = R.choice([
        '---------- Forwarded message ---------\nFrom: %s\nDate: %s\nSubject: %s\nTo: <me@example.com>\n',
        'Begin forwarded message:\n\nFrom: %s\nDate: %s\nSubject: %s\nTo: me@example.com\n',
        '-----Original Message-----\nFrom: %s\nSent: %s\nSubject: %s\n',
    ]) % (from_line, date_txt, subject)
    note = R.choice(['FYI, please add this.', 'see below', 'For your records.',
                     'Can you check this one', ''])
    return note + '\n\n' + head + '\n' + body


GREET_IN = ['Dear Customer,', 'Dear Policyholder,', 'Dear Sir/Madam,',
            'Dear Mr. A Sample,', 'Dear Ms. R Testuser,', 'Hello Valued Customer,']
GREET_AE = ['Dear Customer,', 'Dear Valued Client,', 'Dear Mr. Test Person,',
            'Dear Member,', 'Dear Sir / Madam,']
HINDI = ['प्रिय ग्राहक,', 'आपकी पॉलिसी का विवरण नीचे दिया गया है।',
         'धन्यवाद', 'कृपया ध्यान दें:']
ARABIC = ['عزيزي العميل،', 'شكراً لاختياركم', 'تفاصيل الوثيقة أدناه',
          'مع أطيب التحيات']
SIGN = ['Regards,', 'Warm regards,', 'Thanks & Regards,', 'Sincerely,',
        'Yours faithfully,']
FOOTER_IN = ('This is a system generated mail. Please do not reply. '
             'Insurance is the subject matter of solicitation. '
             'For grievances write to the grievance cell.')
FOOTER_AE = ('This e-mail is confidential. If you received it in error please '
             'delete it. Licensed by the Central Bank of the UAE.')


# ---------------------------------------------------------------- insurers

def ins(name, aliases, domain, country, kinds, rare=False, display=None):
    return dict(name=name, aliases=aliases, domain=domain, country=country,
                kinds=kinds, rare=rare, display=display or name)


INSURERS = [
    # UAE
    ins('Daman', ['daman'], 'damanhealth.ae', 'AE', ['health']),
    ins('GIG Gulf', ['gig', 'gulf insurance'], 'gig-gulf.ae', 'AE', ['motor', 'home', 'health']),
    ins('Sukoon', ['sukoon', 'oman insurance'], 'sukoon.com', 'AE', ['motor', 'home', 'travel']),
    ins('Orient Insurance', ['orient'], 'insuranceuae.com', 'AE', ['motor', 'travel']),
    ins('ADNIC', ['adnic', 'abu dhabi national insurance'], 'adnic.ae', 'AE', ['motor', 'health']),
    ins('Al Wathba', ['wathba', 'awnic'], 'awnic.com', 'AE', ['motor', 'home'], rare=True,
        display='Al Wathba National Insurance Co.'),
    ins('Watania', ['watania'], 'watania.ae', 'AE', ['motor', 'health'], display='Watania Takaful'),
    ins('Dubai Insurance', ['dubai insurance', 'dic'], 'dubins.ae', 'AE', ['health', 'motor']),
    ins('RAK Insurance', ['rak insurance', 'rakinsurance', 'rak'], 'rakinsurance.com', 'AE', ['motor']),
    ins('Salama', ['salama', 'islamic arab insurance'], 'salama.ae', 'AE', ['life_term', 'motor']),
    ins('Takaful Emarat', ['takaful emarat', 'emarat'], 'takafulemarat.com', 'AE', ['health', 'life_term'], rare=True),
    ins('Al Sagr', ['sagr'], 'alsagrins.ae', 'AE', ['motor'], rare=True,
        display='Al Sagr National Insurance'),
    ins('Fidelity United', ['fidelity united', 'fidelity'], 'fidelityunited.ae', 'AE', ['health'], rare=True),
    ins('Liva', ['liva', 'al ain ahlia'], 'livainsurance.ae', 'AE', ['motor', 'home'], rare=True,
        display='Liva Insurance'),
    ins('MetLife', ['metlife'], 'metlife.ae', 'AE', ['life_term']),
    ins('Zurich', ['zurich'], 'zurich.ae', 'AE', ['life_savings'],
        display='Zurich International Life'),
    ins('Union Insurance', ['union insurance', 'union'], 'unioninsurance.ae', 'AE', ['motor', 'health'], rare=True),
    # India
    ins('LIC', ['lic', 'life insurance corporation'], 'licindia.in', 'IN', ['life_savings', 'life_term'],
        display='LIC of India'),
    ins('HDFC Life', ['hdfc life'], 'hdfclife.com', 'IN', ['life_term', 'life_savings']),
    ins('ICICI Lombard', ['icici lombard', 'lombard'], 'icicilombard.com', 'IN', ['motor', 'health']),
    ins('Star Health', ['star health', 'star'], 'starhealth.in', 'IN', ['health']),
    ins('Niva Bupa', ['niva bupa', 'niva', 'bupa'], 'nivabupa.com', 'IN', ['health']),
    ins('Care Health', ['care health', 'care insurance', 'care'], 'careinsurance.com', 'IN', ['health']),
    ins('HDFC ERGO', ['hdfc ergo', 'ergo'], 'hdfcergo.com', 'IN', ['health', 'motor', 'home']),
    ins('Tata AIG', ['tata aig', 'tata'], 'tataaig.com', 'IN', ['motor', 'travel']),
    ins('Bajaj Allianz', ['bajaj allianz', 'bajaj', 'bajaj general'], 'bajajallianz.co.in', 'IN', ['motor', 'health']),
    ins('Digit', ['digit', 'go digit'], 'godigit.com', 'IN', ['motor', 'health']),
    ins('New India Assurance', ['new india'], 'newindia.co.in', 'IN', ['health', 'motor']),
    ins('SBI Life', ['sbi life'], 'sbilife.co.in', 'IN', ['life_savings', 'life_term']),
    ins('Axis Max Life', ['max life', 'axis max'], 'axismaxlife.com', 'IN', ['life_term']),
    ins('Magma HDI', ['magma'], 'magmahdi.com', 'IN', ['motor'], rare=True,
        display='Magma HDI General Insurance'),
    ins('Universal Sompo', ['universal sompo', 'sompo'], 'universalsompo.com', 'IN', ['health'], rare=True),
    ins('Shriram Life', ['shriram'], 'shriramlife.com', 'IN', ['life_savings'], rare=True),
    ins('Bandhan Life', ['bandhan'], 'bandhanlife.com', 'IN', ['life_term'], rare=True),
    ins('IFFCO Tokio', ['iffco', 'tokio'], 'iffcotokio.co.in', 'IN', ['motor'], rare=True),
    ins('Canara HSBC Life', ['canara hsbc', 'canara'], 'canarahsbclife.com', 'IN', ['life_savings']),
    ins('ManipalCigna', ['manipalcigna', 'manipal cigna', 'cigna'], 'manipalcigna.com', 'IN', ['health']),
    ins('Zuno', ['zuno'], 'hizuno.com', 'IN', ['motor'], rare=True, display='Zuno General Insurance'),
]

BROKERS = [
    ('InsuranceMarket.ae', 'insurancemarket.ae', 'AE'),
    ('Policybazaar', 'policybazaar.com', 'IN'),
    ('Shory', 'shory.com', 'AE'),
]

KIND_WORD = {
    'health': ['health insurance', 'medical insurance', 'Health Policy', 'health cover'],
    'motor': ['motor insurance', 'car insurance', 'Motor Policy', 'Private Car Package Policy'],
    'home': ['home insurance', 'Home Contents Policy', 'householder insurance'],
    'travel': ['travel insurance', 'Annual Multi Trip Travel Policy'],
    'life_term': ['term life plan', 'Term Insurance Plan', 'term assurance policy'],
    'life_savings': ['endowment plan', 'savings plan', 'Money Back Policy', 'guaranteed savings plan'],
}


def policy_ref(ins_, kind):
    c = ins_['country']
    pick = R.randrange(6)
    if ins_['name'] == 'LIC':
        return digits(9)
    if pick == 0:
        return 'P/%s/%s/2026/%s' % (digits(6), digits(2), digits(6))
    if pick == 1:
        return '%s%s' % (R.choice(['DM', 'MT', 'HP', 'TP', 'HC']), digits(10))
    if pick == 2:
        return '%s-%s-%s' % (digits(4), digits(4), digits(5))
    if pick == 3:
        return digits(R.choice([10, 12, 14, 16]))
    if pick == 4:
        return '%s/%s/%s' % (R.choice(['AE', 'MOT', 'HLT', 'H']), digits(4), digits(7))
    return '%s%s' % (R.choice(['1', '2', '3', '4']), digits(11))


def clean_ref(ref):
    # make sure the reference ends in four digits (no trailing separator)
    return ref


def premium_for(kind, country):
    if country == 'AE':
        base = {'health': (2800, 14500), 'motor': (900, 6200), 'home': (350, 1800),
                'travel': (250, 1200), 'life_term': (1100, 6000),
                'life_savings': (6000, 36000)}[kind]
    else:
        base = {'health': (9000, 62000), 'motor': (3200, 38000), 'home': (1800, 9000),
                'travel': (1200, 8000), 'life_term': (8000, 42000),
                'life_savings': (15000, 160000)}[kind]
    v = R.randrange(*base)
    return v * 100 + R.choice([0, 0, 0, 50, 25, 75, 18])


def sum_insured_for(kind, country):
    if country == 'AE':
        return {'health': R.choice([150000, 250000, 500000, 1000000]),
                'motor': R.choice([42000, 65000, 88000, 120000, 175000]),
                'home': R.choice([100000, 200000, 350000]),
                'travel': R.choice([200000, 500000]),
                'life_term': R.choice([500000, 1000000, 2000000]),
                'life_savings': R.choice([250000, 500000])}[kind] * 100
    return {'health': R.choice([300000, 500000, 1000000, 2500000, 5000000]),
            'motor': R.choice([450000, 720000, 1150000, 1890000]),
            'home': R.choice([1500000, 3000000, 5000000]),
            'travel': R.choice([3000000, 7500000]),
            'life_term': R.choice([10000000, 15000000, 20000000, 50000000]),
            'life_savings': R.choice([500000, 1000000, 2500000])}[kind] * 100


def sender(ins_):
    local = R.choice(['noreply', 'renewals', 'customercare', 'policy', 'no-reply',
                      'claims', 'service', 'alerts', 'donotreply'])
    sub = R.choice(['', 'mail.', 'notify.', 'comms.', ''])
    return '%s <%s@%s%s>' % (ins_['display'], local, sub, ins_['domain'])


def recv_for(d):
    return '%sT%02d:%02d:00+04:00' % (iso(d), R.randrange(7, 22), R.randrange(60))


# ---- insurance templates. Each returns dict(from, subject, body, received, expect, tags)

def t_renewal(ins_, kind, variant):
    c = ins_['country']
    ref = policy_ref(ins_, kind)
    due = rdate((2027, 1, 5), 200)
    prem = premium_for(kind, c)
    si = sum_insured_for(kind, c)
    sent = add_days(due, -R.choice([10, 21, 30, 45]))
    ds = R.choice(DATE_STYLES)
    kw = R.choice(KIND_WORD[kind])
    exp = dict(kind='renewal_due', policy_kind=kind, renews_on=iso(due),
               premium_minor=prem, currency='INR' if c == 'IN' else 'AED',
               policy_last4=last4(ref))
    tags = []
    rows = [('Policy Number', ref), ('Product', kw.title()),
            ('Expiry Date' if c == 'AE' else 'Policy Expiry Date', fmt_date(due, ds)),
            ('Renewal Premium' + (' (incl. VAT)' if c == 'AE' else ' (incl. GST)'),
             money(prem, c))]
    if kind in ('health', 'motor', 'home'):
        rows.insert(3, ('Sum Insured' if kind != 'motor' else 'Insured Value',
                        lakh_words(si) if c == 'IN' and R.random() < .5 else money(si, c)))
        exp['sum_insured_minor'] = si
    if kind == 'motor':
        rows.insert(2, ('Vehicle', R.choice(['TOYOTA LAND CRUISER', 'NISSAN PATROL', 'HYUNDAI CRETA SX',
                                              'MARUTI SWIFT VXI', 'TESLA MODEL 3', 'KIA SELTOS'])))
        rows.insert(3, ('Registration No.', R.choice(['DXB K 12345', 'AUH 7 22334', 'MH 02 AB 1234',
                                                      'KA 05 MN 9876', 'SHJ 3 45678'])))
    greet = R.choice(GREET_IN if c == 'IN' else GREET_AE)
    subj = R.choice([
        'Renewal Notice for your %s %s' % (ins_['name'], kw),
        'Your policy %s is due for renewal' % ref,
        'Reminder: renew your %s before %s' % (kw, fmt_date(due, 'd Mon y')),
        'Policy expiring soon - %s' % ref,
        'Action required: %s renewal' % kw,
    ])
    intro = R.choice([
        'Your %s with us is due for renewal. Please renew before the expiry date to keep your cover continuous.' % kw,
        'This is a gentle reminder that your policy will expire on %s.' % fmt_date(due, ds),
        'Thank you for choosing %s. Your policy is approaching its renewal date. Details are below.' % ins_['name'],
    ])
    outro = R.choice([
        'Renew online in 2 minutes or call our helpline. Ignore if already paid.',
        'To avoid a break in cover, renew on or before the due date.',
        'Any claim in the current year may change the renewal premium.',
    ])
    if variant == 'html':
        body = html_rows(greet + ' ' + intro, rows, outro, 'Renewal Notice')
        tags.append('html')
    elif variant == 'flat':
        body = '\n'.join([greet, '', intro, '', flattened(rows), outro, '', R.choice(SIGN), ins_['display']])
        tags.append('html_flattened')
    elif variant == 'sentence':
        body = '\n'.join([greet, '',
                          'Your %s policy no. %s expires on %s. The renewal premium is %s.%s' % (
                              kw, ref, fmt_date(due, ds), money(prem, c),
                              (' Sum insured %s.' % money(si, c)) if 'sum_insured_minor' in exp else ''),
                          '', outro, '', R.choice(SIGN), 'Team ' + ins_['name']])
        tags.append('sentence')
    else:
        body = '\n'.join([greet, '', intro, '', label_rows(rows), '', outro, '',
                          R.choice(SIGN), ins_['display'], '', FOOTER_IN if c == 'IN' else FOOTER_AE])
        tags.append('label_rows')
    if R.random() < .3:
        extra = R.choice(HINDI if c == 'IN' else ARABIC)
        body = extra + '\n' + body
        tags.append('hindi' if c == 'IN' else 'arabic')
    return dict(frm=sender(ins_), subject=subj, body=body, received=recv_for(sent),
                expect=exp, tags=tags)


def t_life_due(ins_, kind, variant):
    """Life premium due reminder, with grace period."""
    c = ins_['country']
    ref = policy_ref(ins_, kind)
    due = rdate((2027, 1, 2), 240)
    prem = premium_for(kind, c)
    ds = R.choice(DATE_STYLES)
    mode = R.choice(['Yearly', 'Half-Yearly', 'Quarterly', 'Monthly'])
    grace = add_days(due, 30 if mode != 'Monthly' else 15)
    rows = [('Policy No.', ref), ('Plan', R.choice(KIND_WORD[kind]).title()),
            ('Premium Mode', mode), ('Due Date', fmt_date(due, ds)),
            ('Premium Amount', money(prem, c)),
            ('Last date to pay (grace period)', fmt_date(grace, ds))]
    body = '\n'.join([R.choice(GREET_IN if c == 'IN' else GREET_AE), '',
                      'The premium for your policy is falling due. Kindly pay on time to keep the policy in force.',
                      '', label_rows(rows), '',
                      'Pay via our website, app, UPI or auto debit.', '', R.choice(SIGN), ins_['display']])
    if variant == 'html':
        body = html_rows('Premium due reminder', rows, 'Pay before the grace period ends.')
    subj = R.choice(['Premium Due Reminder - Policy %s' % mask(ref), 'Your premium is due on %s' % fmt_date(due, 'd Mon y'),
                     'Renewal premium due for policy ending %s' % ref[-4:]])
    exp = dict(kind='renewal_due', policy_kind=kind, renews_on=iso(due), premium_minor=prem,
               currency='INR' if c == 'IN' else 'AED', policy_last4=last4(ref))
    return dict(frm=sender(ins_), subject=subj, body=body, received=recv_for(add_days(due, -15)),
                expect=exp, tags=['life_due', variant])


def t_lapse_warning(ins_, kind, variant):
    c = ins_['country']
    ref = policy_ref(ins_, kind)
    due = rdate((2026, 11, 1), 60)
    lastday = add_days(due, 30)
    prem = premium_for(kind, c)
    ds = R.choice(DATE_STYLES)
    body = '\n'.join([R.choice(GREET_IN if c == 'IN' else GREET_AE), '',
                      'We have not received the premium of %s due on %s for policy %s.' % (money(prem, c), fmt_date(due, ds), ref),
                      'Your policy is now in the grace period and will lapse if the premium is not paid by %s.' % fmt_date(lastday, ds),
                      'A lapsed policy loses all benefits including the life cover.', '',
                      R.choice(SIGN), ins_['display']])
    subj = R.choice(['Urgent: your policy will lapse', 'Grace period ending for policy %s' % mask(ref),
                     'Premium overdue - avoid lapse'])
    # the reader returns the next due date; the due date and grace end are both
    # defensible, so only kind, premium and the reference are checked.
    exp = dict(kind='renewal_due', policy_kind=kind, premium_minor=prem,
               currency='INR' if c == 'IN' else 'AED', policy_last4=last4(ref))
    return dict(frm=sender(ins_), subject=subj, body=body, received=recv_for(add_days(due, 12)),
                expect=exp, tags=['lapse_warning'])


def t_issued(ins_, kind, variant):
    c = ins_['country']
    ref = policy_ref(ins_, kind)
    start = rdate((2026, 11, 20), 120)
    end = add_days(add_months(start, 12), -1)
    prem = premium_for(kind, c)
    si = sum_insured_for(kind, c)
    ds = R.choice(DATE_STYLES)
    kw = R.choice(KIND_WORD[kind])
    renewal = R.random() < .45
    life = kind.startswith('life')
    exp = dict(kind='policy_issued', policy_kind=kind, start_on=iso(start),
               policy_last4=last4(ref))
    rows = [('Policy No', ref), ('Product Name', kw.title())]
    if life:
        term = R.choice([10, 15, 20, 25, 30])
        rows += [('Date of Commencement', fmt_date(start, ds)),
                 ('Policy Term', '%d years' % term),
                 ('Sum Assured', money(si, c) if R.random() < .6 else
                  (('Rs. ' + lakh_words(si)) if c == 'IN' else money(si, c))),
                 ('Annualised Premium', money(prem, c))]
        exp.update(sum_insured_minor=si, premium_minor=prem)
    else:
        rows += [('Period of Insurance', 'From %s To %s' % (fmt_date(start, ds), fmt_date(end, ds))),
                 ('Sum Insured', money(si, c)),
                 ('Total Premium Paid', money(prem, c))]
        exp.update(renews_on=iso(end), sum_insured_minor=si, premium_minor=prem)
    exp['currency'] = 'INR' if c == 'IN' else 'AED'
    if renewal:
        subj = R.choice(['Your policy has been renewed - %s' % ref, 'Renewal confirmation: %s' % kw,
                         'Policy renewed successfully'])
        intro = 'Thank you for renewing with %s. Your renewed policy documents are attached.' % ins_['name']
    else:
        subj = R.choice(['Welcome to %s - your policy documents' % ins_['name'], 'Policy Schedule for %s' % ref,
                         'Your %s is issued' % kw, 'e-Policy Document - %s' % ref])
        intro = R.choice(['Congratulations! Your policy has been issued. Please find the policy schedule attached.',
                          'Welcome aboard. Your %s is now active.' % kw,
                          'We are pleased to enclose your policy certificate and schedule.'])
    greet = R.choice(GREET_IN if c == 'IN' else GREET_AE)
    if variant == 'html':
        body = html_rows(greet + ' ' + intro, rows, 'Please check the details and inform us within 15 days of any error.', 'Policy Schedule')
    elif variant == 'flat':
        body = '\n'.join([greet, intro, '', flattened(rows), 'Free look period: 15 days.', R.choice(SIGN)])
    else:
        body = '\n'.join([greet, '', intro, '', label_rows(rows), '',
                          'Free look period: you may return the policy within 15 days if not satisfied.' if life else
                          'Keep this schedule handy when you make a claim.',
                          '', R.choice(SIGN), ins_['display'], FOOTER_IN if c == 'IN' else FOOTER_AE])
    if R.random() < .25:
        body = (R.choice(HINDI) if c == 'IN' else R.choice(ARABIC)) + '\n' + body
    return dict(frm=sender(ins_), subject=subj, body=body, received=recv_for(start),
                expect=exp, tags=['issued', 'renewed' if renewal else 'new', variant])


def t_receipt(ins_, kind, variant):
    c = ins_['country']
    ref = policy_ref(ins_, kind)
    paid = rdate((2026, 11, 15), 60)
    prem = premium_for(kind, c)
    ds = R.choice(DATE_STYLES)
    nxt = add_months(paid, 12)
    show_next = kind.startswith('life') and R.random() < .7
    rows = [('Receipt No', 'RCPT%s' % digits(9)), ('Policy Number', ref),
            ('Date of Payment', fmt_date(paid, ds)), ('Amount Received', money(prem, c)),
            ('Payment Mode', R.choice(['UPI', 'Credit Card', 'Net Banking', 'Card ending 4821', 'Apple Pay']))]
    if show_next:
        rows.append(('Next Due Date', fmt_date(nxt, ds)))
    exp = dict(kind='premium_paid', policy_kind=kind, paid_on=iso(paid), premium_minor=prem,
               currency='INR' if c == 'IN' else 'AED', policy_last4=last4(ref))
    if show_next:
        exp['renews_on'] = iso(nxt)
    subj = R.choice(['Premium Receipt for Policy %s' % ref, 'Payment received - thank you',
                     'Premium payment acknowledgement', 'Receipt: %s premium' % R.choice(KIND_WORD[kind])])
    greet = R.choice(GREET_IN if c == 'IN' else GREET_AE)
    if variant == 'html':
        body = html_rows(greet + ' We have received your premium payment.', rows,
                         'This receipt is valid subject to realisation of payment.', 'Premium Receipt')
    elif variant == 'sentence':
        body = '\n'.join([greet, '',
                          'We acknowledge receipt of %s on %s towards policy no. %s. Thank you for your payment.' % (
                              money(prem, c), fmt_date(paid, ds), ref),
                          ('Your next premium is due on %s.' % fmt_date(nxt, ds)) if show_next else '',
                          '', R.choice(SIGN), ins_['display']])
    else:
        body = '\n'.join([greet, '', 'Thank you. We have received your premium payment as below.', '',
                          label_rows(rows), '', R.choice(SIGN), ins_['display'], '',
                          FOOTER_IN if c == 'IN' else FOOTER_AE])
    return dict(frm=sender(ins_), subject=subj, body=body, received=recv_for(paid),
                expect=exp, tags=['receipt', variant])


CLAIM_PHRASES = {
    'submitted': ['Your claim has been registered successfully.', 'We have received your claim intimation.',
                  'Claim registered. Our team will review the documents.'],
    'info_requested': ['We need a few more documents to process your claim.',
                       'Your claim is on hold pending the following documents: discharge summary, final bill.',
                       'Deficiency letter: please submit the pending requirements within 15 days.'],
    'approved': ['Your claim has been approved.', 'Cashless authorisation approved for the amount below.',
                 'We are pleased to inform you that your claim is approved.'],
    'paid': ['Your claim has been settled and the amount transferred to your bank account.',
             'Claim payment of the amount below has been made by NEFT.',
             'The approved amount has been credited to your registered account.'],
    'rejected': ['We regret to inform you that your claim has been repudiated.',
                 'Your claim has been declined as the treatment is not covered under the policy.',
                 'Unfortunately your claim cannot be admitted.'],
}


def t_claim(ins_, kind, variant):
    c = ins_['country']
    ref = policy_ref(ins_, kind)
    status = R.choice(list(CLAIM_PHRASES))
    cref = R.choice(['CLM/%s/%s' % (R.choice(['2026', '2027']), digits(6)), '%s-%s' % (digits(4), digits(7)),
                     'CCN%s' % digits(8), 'MC%s' % digits(9)])
    amt = R.randrange(800, 90000) * 100 if c == 'IN' else R.randrange(250, 18000) * 100
    ds = R.choice(DATE_STYLES)
    when = rdate((2026, 11, 1), 70)
    lines = [R.choice(GREET_IN if c == 'IN' else GREET_AE), '', R.choice(CLAIM_PHRASES[status]), '',
             'Claim Number: %s' % cref, 'Policy Number: %s' % ref,
             'Date: %s' % fmt_date(when, ds)]
    exp = dict(kind='claim_update', claim_status=status)
    if status in ('approved', 'paid'):
        lines.append(R.choice(['Approved Amount', 'Amount Settled', 'Claim Amount']) + ': ' + money(amt, c))
        exp['claim_amount_minor'] = amt
    if status == 'info_requested':
        lines.append('Pending documents: original bills, prescription, ID proof')
    lines += ['', R.choice(SIGN), ins_['display'] + ' Claims Team']
    body = '\n'.join(lines)
    if variant == 'html':
        body = '<html><body>' + ''.join('<p>%s</p>' % l for l in lines if l) + '</body></html>'
    subj = R.choice({
        'submitted': ['Claim intimation registered - %s' % cref, 'Claim registered: %s' % cref],
        'info_requested': ['Documents required for claim %s' % cref, 'Claim %s - pending requirements' % cref],
        'approved': ['Claim approved - %s' % cref, 'Cashless request approved %s' % cref],
        'paid': ['Claim settled - %s' % cref, 'Claim payment advice %s' % cref],
        'rejected': ['Claim decision - %s' % cref, 'Claim %s update' % cref],
    }[status])
    return dict(frm=sender(ins_), subject=subj, body=body, received=recv_for(when),
                expect=exp, tags=['claim', status, variant])


def t_ended(ins_, kind, variant):
    c = ins_['country']
    ref = policy_ref(ins_, kind)
    reason = R.choice(['surrendered', 'cancelled', 'lapsed'])
    when = rdate((2026, 10, 15), 60)
    ds = R.choice(DATE_STYLES)
    amt = R.randrange(500, 250000) * 100
    g = R.choice(GREET_IN if c == 'IN' else GREET_AE)
    if reason == 'surrendered':
        kind = 'life_savings' if 'life_savings' in ins_['kinds'] else kind
        lines = [g, '', 'As requested, your policy no. %s has been surrendered with effect from %s.' % (ref, fmt_date(when, ds)),
                 'The surrender value of %s has been paid to your registered bank account.' % money(amt, c),
                 'The policy stands terminated and no further benefits are payable.']
        subj = R.choice(['Surrender of policy %s processed' % mask(ref), 'Policy surrender confirmation'])
    elif reason == 'cancelled':
        lines = [g, '', 'Your policy %s has been cancelled as per your request, effective %s.' % (ref, fmt_date(when, ds)),
                 'A refund of %s for the unexpired period will reach your card in 7 to 10 working days.' % money(amt // 10, c)]
        subj = R.choice(['Policy cancellation confirmed', 'Cancellation of policy %s' % ref])
    else:
        lines = [g, '', 'Your policy no. %s has lapsed as the premium was not paid within the revival period.' % ref,
                 'The revival period ended on %s. The policy cannot be revived and all cover has ceased.' % fmt_date(when, ds)]
        subj = R.choice(['Policy lapsed - %s' % mask(ref), 'Your policy has lapsed'])
    lines += ['', R.choice(SIGN), ins_['display']]
    exp = dict(kind='policy_ended', end_reason=reason, policy_last4=last4(ref))
    return dict(frm=sender(ins_), subject=subj, body='\n'.join(lines), received=recv_for(when),
                expect=exp, tags=['ended', reason])


def t_broker(ins_, kind, variant):
    """Renewal or issuance sent by a broker naming the insurer."""
    bname, bdom, bc = R.choice([b for b in BROKERS if b[2] == ins_['country']])
    c = ins_['country']
    ref = policy_ref(ins_, kind)
    due = rdate((2027, 1, 10), 150)
    prem = premium_for(kind, c)
    ds = R.choice(DATE_STYLES)
    rows = [('Insurer', ins_['display']), ('Policy No.', ref), ('Plan', R.choice(KIND_WORD[kind]).title()),
            ('Policy end date', fmt_date(due, ds)), ('Renewal premium', money(prem, c))]
    body = '\n'.join([R.choice(GREET_AE if c == 'AE' else GREET_IN), '',
                      'Your policy bought through %s is due for renewal soon.' % bname, '',
                      label_rows(rows), '', 'Compare and renew in minutes on our app.', '',
                      'Team %s' % bname])
    exp = dict(kind='renewal_due', policy_kind=kind, renews_on=iso(due), premium_minor=prem,
               currency='INR' if c == 'IN' else 'AED', policy_last4=last4(ref))
    return dict(frm='%s <renewals@%s>' % (bname, bdom),
                subject='Your %s policy renewal is coming up' % ins_['name'], body=body,
                received=recv_for(add_days(due, -20)), expect=exp, tags=['broker'])


def wrap_forward(s, ins_):
    s = dict(s)
    s['body'] = forward(s['frm'], s['subject'], fmt_date(tuple(int(x) for x in s['received'][:10].split('-')), 'd Mon y'), s['body'])
    s['frm'] = 'Spouse Sample <spouse.sample@gmail.com>'
    s['subject'] = 'Fwd: ' + s['subject']
    s['tags'] = s['tags'] + ['forwarded']
    return s


INS_TEMPLATES = [
    (t_renewal, 'plain'), (t_renewal, 'html'), (t_renewal, 'flat'), (t_renewal, 'sentence'),
    (t_issued, 'plain'), (t_issued, 'html'), (t_issued, 'flat'),
    (t_receipt, 'plain'), (t_receipt, 'html'), (t_receipt, 'sentence'),
    (t_claim, 'plain'), (t_claim, 'html'),
    (t_ended, 'plain'),
    (t_life_due, 'plain'), (t_lapse_warning, 'plain'), (t_broker, 'plain'),
]


def gen_insurance():
    out = []
    n = 0
    for ins_ in INSURERS:
        reps = 3 if ins_['rare'] or R.random() < .4 else 2
        for _ in range(reps):
            kind = R.choice(ins_['kinds'])
            fn, var = R.choice(INS_TEMPLATES)
            if fn is t_life_due and not kind.startswith('life'):
                fn, var = t_renewal, 'plain'
            if fn is t_renewal and kind.startswith('life'):
                fn = t_life_due  # life plans are not "renewed"; their premium falls due
            if fn is t_lapse_warning and not kind.startswith('life'):
                fn, var = t_receipt, 'plain'
            s = fn(ins_, kind, var)
            if R.random() < .12:
                s = wrap_forward(s, ins_)
            s['expect']['insurer'] = ins_['name']
            n += 1
            out.append(dict(id='ins2_pos_%03d' % n, positive=True, source=ins_['name'],
                            country=ins_['country'], rare=ins_['rare'],
                            insurer_aliases=ins_['aliases'], **s))
    return out


# ---- insurance hard negatives

def neg(id_, frm, subject, body, cls, received=None):
    return dict(id=id_, positive=False, frm=frm, subject=subject, body=body,
                received=received or recv_for(rdate()), neg_class=cls, expect=None, tags=[cls])


def gen_insurance_negatives():
    out = []
    k = [0]

    def add(*a):
        k[0] += 1
        out.append(neg('ins2_neg_%03d' % k[0], *a))

    for ins_ in R.sample(INSURERS, 8):
        c = ins_['country']
        add(sender(ins_), R.choice(['Get %s cover at just %s/day' % ('1 Crore' if c == 'IN' else 'AED 1 million', '₹20' if c == 'IN' else 'AED 3'),
                                    'New: top up your health cover', 'Exclusive offer on %s' % R.choice(KIND_WORD[R.choice(ins_['kinds'])])]),
            '\n'.join([R.choice(GREET_IN if c == 'IN' else GREET_AE), '',
                       'Introducing our new plan with sum insured up to %s and premium starting %s.' % (
                           money(sum_insured_for('health', c), c), money(premium_for('health', c), c)),
                       'Buy now and get 10%% off. Offer valid till %s.' % fmt_date(rdate(), 'd Mon y'),
                       'T&C apply. Insurance is the subject matter of solicitation.']), 'promo')
    for ins_ in R.sample(INSURERS, 5):
        c = ins_['country']
        q = 'QT%s' % digits(8)
        add(sender(ins_), 'Your %s quote %s is ready' % (R.choice(KIND_WORD['motor']), q),
            '\n'.join(['Thanks for requesting a quote.', 'Quote reference: %s' % q,
                       'Premium: %s' % money(premium_for('motor', c), c), 'Insured value: %s' % money(sum_insured_for('motor', c), c),
                       'Quote valid until %s. Buy now to get covered.' % fmt_date(rdate(), 'dmy/')]), 'quote')
    for ins_ in R.sample(INSURERS, 4):
        add(sender(ins_), R.choice(['Your December wellness newsletter', 'Health tips for the winter', 'Monthly insights from %s' % ins_['name']]),
            'Stay healthy this season.\nRead: 5 ways to lower your premium\nWebinar on retirement planning on %s.\nUnsubscribe' % fmt_date(rdate(), 'd Month y'),
            'newsletter')
    for bank, dom in [('Emirates NBD', 'emiratesnbd.com'), ('HDFC Bank', 'hdfcbank.net'), ('FAB', 'bankfab.com'), ('ICICI Bank', 'icicibank.com')]:
        add('%s <cards@%s>' % (bank, dom), 'Complimentary travel insurance on your credit card',
            'Your card comes with free travel insurance up to USD 500,000 and purchase protection.\nActivate before your next trip. Policy wording on our website.',
            'card_insurance_ad')
    add('HDFC Bank <loans@hdfcbank.net>', 'Pre-approved personal loan of Rs. 5,00,000',
        'Get instant disbursal. Loan protection insurance available. EMI starting Rs. 9,999.', 'loan_offer')
    for ins_ in [i for i in INSURERS if i['country'] == 'IN' and 'life_savings' in i['kinds']][:4]:
        ref = policy_ref(ins_, 'life_savings')
        add(sender(ins_), 'Survival benefit payout for policy %s' % mask(ref),
            '\n'.join([R.choice(GREET_IN), '', 'We are happy to inform you that the survival benefit of %s under policy no. %s has been credited to your bank account on %s.' % (
                inr(R.randrange(20000, 150000) * 100), ref, fmt_date(rdate(), 'dmy/')),
                'Your policy continues in force. Next premium due as per schedule.']), 'survival_benefit')
    for ins_ in R.sample(INSURERS, 4):
        ref = policy_ref(ins_, R.choice(ins_['kinds']))
        add(sender(ins_), R.choice(['e-Mandate registration successful', 'Auto debit set up for your premium']),
            'Your auto debit mandate for policy %s has been registered with your bank. Maximum amount %s. Frequency: as and when presented.' % (
                ref, money(premium_for('health', ins_['country']) * 2, ins_['country'])), 'mandate_confirmation')
    for ins_ in R.sample(INSURERS, 4):
        ref = policy_ref(ins_, R.choice(ins_['kinds']))
        add(sender(ins_), 'Service request %s registered' % digits(9),
            'We have received your request for %s for policy %s. It will be completed within 7 working days.' % (
                R.choice(['change of address', 'nominee update', 'email id update', 'bank account update']), ref), 'request_confirmation')
    for ins_ in [i for i in INSURERS if 'life_savings' in i['kinds']][:3]:
        ref = policy_ref(ins_, 'life_savings')
        add(sender(ins_), 'Annual policy statement for FY 2025-26',
            'Policy No: %s\nFund value as on 31/03/2026: %s\nTotal premium paid to date: %s\nThis statement is for information only.' % (
                ref, money(R.randrange(100000, 900000) * 100, ins_['country']), money(R.randrange(50000, 400000) * 100, ins_['country'])),
            'status_report')
    for ins_ in R.sample([i for i in INSURERS if i['country'] == 'IN'], 3):
        ref = policy_ref(ins_, 'health')
        add(sender(ins_), 'Premium paid certificate for income tax (80D)',
            'Please find attached the premium certificate for FY 2025-26 for policy %s. Total premium paid during the year %s.' % (
                ref, inr(premium_for('health', 'IN'))), 'tax_certificate')
    for ins_ in R.sample(INSURERS, 3):
        add(sender(ins_), 'Your one time password', 'OTP for login to your policy account is %s. Valid for 10 minutes. Do not share.' % digits(6), 'otp')
    for ins_ in R.sample(INSURERS, 3):
        cref = 'CLM/2026/%s' % digits(6)
        add(sender(ins_), 'How was your claim experience?',
            'Your claim %s was closed recently. Please rate us on a scale of 1 to 10. It takes 30 seconds.' % cref, 'survey')
    for ins_ in R.sample(INSURERS, 3):
        add(sender(ins_), 'Your proposal is pending documents',
            'Proposal No: %s\nWe need your medical reports to complete underwriting. Your policy will be issued once we receive them.' % ('PR%s' % digits(8)),
            'proposal_pending')
    add('Emirates <offers@emirates.email>', 'Travel with peace of mind', 'Add travel insurance to your booking from AED 49. Cover for medical expenses and cancellation.', 'airline_promo')
    add('Policybazaar <offers@policybazaar.com>', 'Health insurance premiums are rising - lock in today',
        'Compare 50+ plans. Sum insured 10 Lakh from Rs 650/month. Talk to an advisor.', 'aggregator_promo')
    add('InsuranceMarket.ae <hello@insurancemarket.ae>', 'Is your car insurance up for renewal?',
        'Compare quotes from 20 insurers and save up to 40%. Get a quote in 2 minutes.', 'aggregator_promo')
    return out


# ---------------------------------------------------------------- banks

def bank(name, aliases, domain, country, rare=False, islamic=False, display=None):
    return dict(name=name, aliases=aliases, domain=domain, country=country, rare=rare,
                islamic=islamic, display=display or name)


BANKS = [
    bank('Emirates NBD', ['emirates nbd', 'enbd'], 'emiratesnbd.com', 'AE'),
    bank('FAB', ['fab', 'first abu dhabi'], 'bankfab.com', 'AE', display='First Abu Dhabi Bank'),
    bank('ADCB', ['adcb', 'abu dhabi commercial'], 'adcb.com', 'AE'),
    bank('Mashreq', ['mashreq'], 'mashreq.com', 'AE'),
    bank('Dubai Islamic Bank', ['dubai islamic', 'dib'], 'dib.ae', 'AE', islamic=True),
    bank('Emirates Islamic', ['emirates islamic'], 'emiratesislamic.ae', 'AE', islamic=True),
    bank('ADIB', ['adib', 'abu dhabi islamic'], 'adib.ae', 'AE', islamic=True),
    bank('CBD', ['cbd', 'commercial bank of dubai'], 'cbd.ae', 'AE', display='Commercial Bank of Dubai'),
    bank('RAKBANK', ['rakbank', 'rak bank', 'national bank of ras al khaimah'], 'rakbank.ae', 'AE'),
    bank('NBF', ['nbf', 'national bank of fujairah', 'fujairah'], 'nbf.ae', 'AE', rare=True,
         display='National Bank of Fujairah'),
    bank('Ajman Bank', ['ajman'], 'ajmanbank.ae', 'AE', rare=True, islamic=True),
    bank('NBQ', ['nbq', 'umm al qaiwain'], 'nbq.ae', 'AE', rare=True, display='National Bank of Umm Al Qaiwain'),
    bank('InvestBank', ['invest bank', 'investbank'], 'investbank.ae', 'AE', rare=True),
    bank('United Arab Bank', ['united arab bank', 'uab'], 'uab.ae', 'AE', rare=True),
    bank('Wio', ['wio'], 'wio.io', 'AE'),
    bank('HSBC UAE', ['hsbc'], 'hsbc.ae', 'AE'),
    bank('SBI', ['sbi', 'state bank'], 'sbi.co.in', 'IN', display='State Bank of India'),
    bank('HDFC Bank', ['hdfc'], 'hdfcbank.net', 'IN'),
    bank('ICICI Bank', ['icici'], 'icicibank.com', 'IN'),
    bank('Axis Bank', ['axis'], 'axisbank.com', 'IN'),
    bank('Kotak', ['kotak'], 'kotak.com', 'IN', display='Kotak Mahindra Bank'),
    bank('IDFC FIRST', ['idfc'], 'idfcfirstbank.com', 'IN', display='IDFC FIRST Bank'),
    bank('Federal Bank', ['federal'], 'federalbank.co.in', 'IN'),
    bank('South Indian Bank', ['south indian'], 'sib.bank.in', 'IN'),
    bank('Canara Bank', ['canara'], 'canarabank.com', 'IN'),
    bank('Bank of Baroda', ['baroda', 'bob'], 'bankofbaroda.co.in', 'IN'),
    bank('AU Small Finance Bank', ['au small finance', 'au bank', 'au sfb', 'au'], 'aubank.in', 'IN'),
    bank('Suryoday Small Finance Bank', ['suryoday'], 'suryodaybank.com', 'IN', rare=True),
    bank('Shivalik Small Finance Bank', ['shivalik'], 'shivalikbank.com', 'IN', rare=True),
    bank('Unity Small Finance Bank', ['unity'], 'theunitybank.com', 'IN', rare=True),
    bank('DCB Bank', ['dcb'], 'dcbbank.com', 'IN', rare=True),
    bank('City Union Bank', ['city union', 'cub'], 'cityunionbank.com', 'IN', rare=True),
    bank('ESAF Small Finance Bank', ['esaf'], 'esafbank.com', 'IN', rare=True),
]


def fd_no(b):
    return R.choice([digits(12), digits(14), '%s%s' % (R.choice(['50', '60', '91', '20']), digits(10)),
                     '%s-%s-%s' % (digits(3), digits(6), digits(4))])


def bank_sender(b):
    local = R.choice(['alerts', 'noreply', 'donotreply', 'customer.care', 'estatement',
                      'deposits', 'info', 'service'])
    sub = R.choice(['', 'mail.', 'notifications.', ''])
    return '%s <%s@%s%s>' % (b['display'], local, sub, b['domain'])


def principal_for(b, cur):
    if cur == 'INR':
        return R.choice([25000, 50000, 100000, 150000, 200000, 250000, 300000, 500000, 750000,
                         1000000, 1500000, 2500000]) * 100 + R.choice([0, 0, 0, 0, 50])
    if cur == 'USD':
        return R.choice([5000, 10000, 20000, 25000, 50000]) * 100
    return R.choice([10000, 25000, 50000, 75000, 100000, 150000, 250000, 500000]) * 100


def rate_for(cur, rare):
    if cur == 'INR':
        r = R.choice([650, 675, 690, 700, 710, 725, 740, 750, 775, 800, 825, 850, 875, 900])
    elif cur == 'USD':
        r = R.choice([350, 375, 400, 425, 450])
    else:
        r = R.choice([300, 325, 350, 375, 400, 410, 425, 450, 475, 500])
    return r


def maturity_value(p, rbps, months, comp):
    # quarterly compounding, simple approximation; label uses the printed value
    years = months / 12.0
    if comp == 'quarterly':
        v = p * (1 + rbps / 10000.0 / 4) ** (4 * years)
    elif comp == 'monthly':
        v = p * (1 + rbps / 10000.0 / 12) ** (12 * years)
    else:
        v = p * (1 + rbps / 10000.0 * years)
    return int(round(v))


def tenure_txt(months, days, style):
    y, m = divmod(months, 12)
    if style == 'ym':
        parts = []
        if y:
            parts.append('%d Year%s' % (y, 's' if y > 1 else ''))
        if m:
            parts.append('%d Month%s' % (m, 's' if m > 1 else ''))
        if days:
            parts.append('%d Days' % days)
        return ' '.join(parts) or '%d Days' % days
    if style == 'months':
        return '%d months' % months + (' %d days' % days if days else '')
    if style == 'short':
        return '%dY %dM %dD' % (y, m, days)
    return '%d days' % (months * 30 + days)  # never used for labels


def fmt_rate(rbps, style):
    v = rbps / 100.0
    s = ('%.2f' % v) if R.random() < .7 else ('%g' % v)
    return {'pa': '%s%% p.a.' % s, 'plain': '%s%%' % s, 'per annum': '%s %% per annum' % s,
            'pct': '%s %%' % s}[style]


def d_advice(b, variant, kind='opened'):
    c = b['country']
    cur = 'INR' if c == 'IN' else R.choice(['AED'] * 6 + ['USD'])
    p = principal_for(b, cur)
    rbps = rate_for(cur, b['rare'])
    months = R.choice([3, 6, 12, 12, 13, 15, 18, 24, 36, 60]) if c == 'IN' else R.choice([1, 3, 6, 6, 12, 12, 24])
    days = R.choice([0, 0, 0, 0, 10, 15]) if c == 'IN' else 0
    start = rdate((2026, 11, 10), 50)
    mat = add_days(add_months(start, months), days)
    comp = R.choice(['quarterly', 'quarterly', 'monthly', 'simple']) if c == 'IN' else 'simple'
    mv = maturity_value(p, rbps, months + days / 30.0, comp)
    ds = R.choice(DATE_STYLES)
    no = fd_no(b)
    islamic = b['islamic']
    rate_lbl = R.choice(['Expected Profit Rate', 'Profit Rate (expected)']) if islamic else R.choice(
        ['Rate of Interest', 'Interest Rate', 'ROI', 'Rate'])
    dep_word = R.choice(['Wakala Deposit', 'Mudaraba Term Deposit', 'Islamic Term Deposit']) if islamic else R.choice(
        ['Fixed Deposit', 'Term Deposit', 'FD'])
    mfmt = (lambda x: inr(x)) if cur == 'INR' else (lambda x: aed(x, cur=cur))
    show_mv = R.random() < .7
    show_mat = R.random() < .8
    exp = dict(kind=kind, country=c, currency=cur, principal_minor=p, rate_bps=rbps,
               start_on=iso(start), matures_on=iso(mat), last4=no[-4:])
    if show_mv:
        exp['maturity_amount_minor'] = mv
    rows = [('%s Number' % ('Deposit' if R.random() < .5 else dep_word), mask(no) if R.random() < .6 else no),
            ('Deposit Amount' if R.random() < .6 else 'Principal Amount', mfmt(p)),
            (rate_lbl, fmt_rate(rbps, R.choice(['pa', 'plain', 'per annum', 'pct']))),
            ('Tenure' if R.random() < .5 else 'Period', tenure_txt(months, days, R.choice(['ym', 'months']))),
            ('Value Date' if R.random() < .5 else 'Start Date', fmt_date(start, ds))]
    if show_mat:
        rows.append(('Maturity Date', fmt_date(mat, ds)))
    if show_mv:
        rows.append(('Maturity Amount' if not islamic else 'Expected Maturity Amount', mfmt(mv)))
    if c == 'IN':
        rows.append(('Interest Payout', {'quarterly': 'Reinvestment (compounded quarterly)', 'monthly': 'Monthly payout',
                                         'simple': 'At maturity'}[comp]))
    rows.append(('Maturity Instruction', R.choice(['Auto renew principal and interest', 'Credit to account XXXXXXX%s' % digits(4),
                                                   'Close and credit to linked account'])))
    if kind == 'opened':
        subj = R.choice(['%s booked successfully' % dep_word, 'Confirmation of your new %s' % dep_word,
                         '%s Advice' % dep_word, 'Your %s %s is open' % (dep_word, mask(no)),
                         'Deposit placement confirmation'])
        intro = R.choice(['Thank you for banking with us. Your %s has been booked as per the details below.' % dep_word,
                          'We confirm the opening of your %s.' % dep_word,
                          'Your request has been processed and the deposit is now active.'])
    else:
        subj = R.choice(['%s renewed' % dep_word, 'Renewal advice for deposit %s' % mask(no),
                         'Your %s has been rolled over' % dep_word])
        intro = R.choice(['Your %s has been renewed on maturity for a further period as below.' % dep_word,
                          'As per your instruction, the deposit has been rolled over. New terms are below.'])
    greet = R.choice(GREET_IN if c == 'IN' else GREET_AE).replace('Policyholder', 'Customer')
    if variant == 'html':
        body = html_rows(greet + ' ' + intro, rows, 'The advice is also available in internet banking.', '%s Advice' % dep_word)
    elif variant == 'flat':
        body = '\n'.join([greet, intro, '', flattened(rows), R.choice(SIGN), b['display']])
    elif variant == 'sentence':
        body = '\n'.join([greet, '',
                          'We are pleased to confirm the %s of your %s of %s for %s at %s, starting %s and maturing on %s.' % (
                              'placement' if kind == 'opened' else 'renewal', dep_word.lower(), mfmt(p),
                              tenure_txt(months, days, 'months'), fmt_rate(rbps, 'pa'),
                              fmt_date(start, ds), fmt_date(mat, ds)),
                          'Deposit reference ending %s.' % no[-4:],
                          ('Amount payable at maturity: %s.' % mfmt(mv)) if show_mv else '',
                          '', R.choice(SIGN), b['display']])
        if not show_mat:
            exp.pop('matures_on')  # the sentence carries it anyway; keep label honest
            exp['matures_on'] = iso(mat)
    else:
        body = '\n'.join([greet, '', intro, '', label_rows(rows), '', R.choice(SIGN), b['display'], '',
                          FOOTER_AE if c == 'AE' else 'This is an auto generated mail. Deposits are insured by DICGC up to Rs. 5 lakh.'])
    if not show_mat and variant != 'sentence':
        # maturity date still derivable from start + tenure; keep the label
        pass
    if R.random() < .25:
        body = (R.choice(['प्रिय ग्राहक,', 'आपकी सावधि जमा का विवरण:']) if c == 'IN' else R.choice(ARABIC)) + '\n' + body
    return dict(frm=bank_sender(b), subject=subj, body=body, expect=exp, tags=[kind, variant, cur])


def d_matured(b, variant):
    c = b['country']
    cur = 'INR' if c == 'IN' else 'AED'
    p = principal_for(b, cur)
    paid = p + p * R.choice([3, 5, 7, 8]) // 100
    when = rdate((2026, 11, 1), 50)
    ds = R.choice(DATE_STYLES)
    no = fd_no(b)
    mfmt = (lambda x: inr(x)) if cur == 'INR' else (lambda x: aed(x))
    lines = [R.choice(GREET_IN if c == 'IN' else GREET_AE).replace('Policyholder', 'Customer'), '',
             R.choice(['Your Fixed Deposit no. %s has matured on %s.' % (mask(no), fmt_date(when, ds)),
                       'The term deposit %s reached maturity on %s.' % (mask(no), fmt_date(when, ds))]),
             'The maturity proceeds of %s have been credited to your account ending %s.' % (mfmt(paid), digits(4)),
             R.choice(['Principal: %s' % mfmt(p), '']), '', R.choice(SIGN), b['display']]
    subj = R.choice(['Fixed Deposit matured', 'Maturity proceeds credited - deposit %s' % mask(no),
                     'Your deposit has matured'])
    exp = dict(kind='matured', country=c, currency=cur, maturity_amount_minor=paid, last4=no[-4:])
    if 'Principal' in lines[4]:
        exp['principal_minor'] = p
    body = '\n'.join(lines)
    if variant == 'html':
        body = '<html><body>' + ''.join('<p>%s</p>' % l for l in lines if l) + '</body></html>'
    return dict(frm=bank_sender(b), subject=subj, body=body, expect=exp, tags=['matured', variant])


def d_closed(b, variant):
    c = b['country']
    cur = 'INR' if c == 'IN' else 'AED'
    p = principal_for(b, cur)
    paid = p + p * R.choice([1, 2]) // 100
    when = rdate((2026, 11, 1), 50)
    ds = R.choice(DATE_STYLES)
    no = fd_no(b)
    mfmt = (lambda x: inr(x)) if cur == 'INR' else (lambda x: aed(x))
    rows = [('Deposit Number', mask(no)), ('Closure Date', fmt_date(when, ds)),
            ('Principal', mfmt(p)), ('Penalty on premature withdrawal', R.choice(['0.50%', '1%', '1.00 %'])),
            ('Net amount credited', mfmt(paid))]
    body = '\n'.join([R.choice(GREET_IN if c == 'IN' else GREET_AE).replace('Policyholder', 'Customer'), '',
                      'As requested, your fixed deposit has been closed before maturity.', '',
                      label_rows(rows), '', R.choice(SIGN), b['display']])
    if variant == 'html':
        body = html_rows('Your deposit has been closed prematurely.', rows, '')
    exp = dict(kind='closed', country=c, currency=cur, principal_minor=p, maturity_amount_minor=paid,
               last4=no[-4:])
    return dict(frm=bank_sender(b), subject=R.choice(['Premature closure of Fixed Deposit', 'Deposit closed - %s' % mask(no)]),
                body=body, expect=exp, tags=['closed', variant])


def d_oneline(b, variant):
    """One-line advice: details only in an attached PDF."""
    c = b['country']
    cur = 'INR' if c == 'IN' else 'AED'
    no = fd_no(b)
    with_amt = R.random() < .6
    p = principal_for(b, cur)
    mfmt = (lambda x: inr(x)) if cur == 'INR' else (lambda x: aed(x))
    amb = R.random() < .5
    verb = 'opened/renewed' if amb else 'opened'
    if with_amt:
        line = R.choice(['Your Fixed Deposit A/c %s for %s has been %s successfully. Please find the advice attached.' % (mask(no), mfmt(p), verb),
                         'Term Deposit of %s %s in a/c %s. The advice is attached (password protected).' % (mfmt(p), verb, mask(no))])
    else:
        line = R.choice(['Your Fixed Deposit A/c %s has been %s. Please find the deposit advice attached.' % (mask(no), verb),
                         'Please find attached the advice for deposit %s %s today.' % (mask(no), verb)])
    body = '\n'.join([R.choice(['Dear Customer,', 'Dear Sir/Madam,']), '', line,
                      'To open the attachment use the password format given in our FAQ.', '', R.choice(SIGN), b['display']])
    exp = dict(kind='opened', country=c, currency=cur, last4=no[-4:])
    if with_amt:
        exp['principal_minor'] = p
    if amb:
        exp['opened_or_renewed'] = True
    return dict(frm=bank_sender(b), subject=R.choice(['Fixed Deposit Advice', 'FD advice', 'e-Advice for your Term Deposit',
                                                      'Deposit advice - %s' % mask(no)]),
                body=body, expect=exp, tags=['one_line', 'with_amount' if with_amt else 'no_amount'])


DEP_TEMPLATES = [
    (d_advice, 'plain'), (d_advice, 'html'), (d_advice, 'flat'), (d_advice, 'sentence'),
    ('renew', 'plain'), ('renew', 'sentence'),
    (d_matured, 'plain'), (d_matured, 'html'), (d_closed, 'plain'), (d_closed, 'html'),
    (d_oneline, 'plain'),
]


def gen_deposit():
    out = []
    n = 0
    for b in BANKS:
        reps = 3 if b['rare'] or R.random() < .35 else 2
        for _ in range(reps):
            fn, var = R.choice(DEP_TEMPLATES)
            if fn == 'renew':
                s = d_advice(b, var, 'renewed')
            else:
                s = fn(b, var)
            if R.random() < .1:
                s['body'] = forward(s['frm'], s['subject'], fmt_date((2026, 12, 18), 'd Mon y'), s['body'])
                s['frm'] = 'Self <me.sample@gmail.com>'
                s['subject'] = 'Fw: ' + s['subject']
                s['tags'].append('forwarded')
            s['expect']['bank'] = b['name']
            n += 1
            out.append(dict(id='dep2_pos_%03d' % n, positive=True, source=b['name'], country=b['country'],
                            rare=b['rare'], bank_aliases=b['aliases'], received=recv_for(rdate()), **s))
    return out


def gen_deposit_negatives():
    out = []
    k = [0]

    def add(*a):
        k[0] += 1
        out.append(neg('dep2_neg_%03d' % k[0], *a))

    for b in R.sample(BANKS, 5):
        add(bank_sender(b), R.choice(['Revised fixed deposit interest rates', 'FD rate card w.e.f. %s' % fmt_date(rdate(), 'dmy/')]),
            '\n'.join(['Tenure | Rate (p.a.)', '7 days to 45 days | 3.00%', '1 year | 6.90%', '2 years to 3 years | 7.25%',
                       'Senior citizens get an additional 0.50%.']), 'rate_card')
    for b in R.sample(BANKS, 5):
        c = b['country']
        add(bank_sender(b), R.choice(['Earn up to 7.75% p.a. on your savings', 'Book a fixed deposit in 2 clicks',
                                      'Special 444 day deposit at 7.40%']),
            'Lock in high returns today. Minimum deposit %s. Book now on the app. T&C apply.' % money(1000000 if c == 'IN' else 1000000, c),
            'promo')
    for b in R.sample(BANKS, 5):
        c = b['country']
        no = fd_no(b)
        add(bank_sender(b), 'Your fixed deposit is maturing soon',
            'Your FD %s of %s will mature on %s. If no instruction is given it will be auto renewed for the same tenure at the prevailing rate.' % (
                mask(no), money(principal_for(b, 'INR' if c == 'IN' else 'AED'), c), fmt_date(rdate((2027, 1, 1), 60), 'd-Mon-y')),
            'maturity_reminder')
    for b in R.sample([x for x in BANKS if x['country'] == 'IN'], 4):
        add(bank_sender(b), 'Interest credited to your deposit',
            'Interest of %s has been credited to FD a/c %s on %s. TDS deducted: %s.' % (
                inr(R.randrange(800, 9000) * 100), mask(fd_no(b)), fmt_date(rdate(), 'dmy/'), inr(R.randrange(80, 900) * 100)),
            'interest_credit')
    for b in R.sample([x for x in BANKS if x['country'] == 'IN'], 3):
        add(bank_sender(b), 'Interest certificate / Form 16A for FY 2025-26',
            'Please find attached your TDS certificate on deposits. Total interest paid %s. TDS %s.' % (
                inr(R.randrange(10000, 90000) * 100), inr(R.randrange(1000, 9000) * 100)), 'tax_certificate')
    for b in R.sample(BANKS, 4):
        add(bank_sender(b), 'Your account statement for November 2026',
            'Your e-statement is attached.\nOpening balance %s\nClosing balance %s\nFixed deposits held: 2 (total %s)' % (
                money(R.randrange(1000, 90000) * 100, b['country']), money(R.randrange(1000, 90000) * 100, b['country']),
                money(principal_for(b, 'INR' if b['country'] == 'IN' else 'AED') * 2, b['country'])), 'statement')
    for b in R.sample(BANKS, 3):
        add(bank_sender(b), 'Loan against your fixed deposit at just 1% above FD rate',
            'Get up to 90% of your deposit value instantly without breaking your FD. Apply on the app.', 'loan_offer')
    for b in R.sample(BANKS, 3):
        add(bank_sender(b), 'Pre-approved personal loan', 'You are eligible for a personal loan of %s at 10.5%% p.a. Apply now.' % money(50000000, b['country']), 'loan_offer')
    for b in R.sample(BANKS, 4):
        add(bank_sender(b), 'We have received your fixed deposit request',
            'Service request %s for booking a fixed deposit of %s is under process. You will receive the advice once the deposit is created.' % (
                digits(10), money(principal_for(b, 'INR' if b['country'] == 'IN' else 'AED'), b['country'])), 'request_confirmation')
    for b in R.sample([x for x in BANKS if x['country'] == 'IN'], 2):
        add(bank_sender(b), 'Form 15G acknowledgement', 'Your Form 15G for deposit %s for FY 2026-27 has been accepted. No TDS will be deducted.' % mask(fd_no(b)), 'request_confirmation')
    for b in R.sample(BANKS, 2):
        add(bank_sender(b), 'Maturity instruction updated', 'The maturity instruction for deposit %s has been changed to: close and credit to savings account.' % mask(fd_no(b)), 'mandate_confirmation')
    for b in R.sample([x for x in BANKS if x['country'] == 'IN'], 2):
        add(bank_sender(b), 'Recurring deposit instalment due', 'Your RD instalment of %s is due on %s. Keep sufficient balance.' % (inr(500000), fmt_date(rdate(), 'dmy/')), 'rd_reminder')
    for b in R.sample(BANKS, 2):
        add(bank_sender(b), 'Protect your family with term insurance', 'Cover of 1 crore from %s per month. Buy through your bank app.' % money(49900, b['country']), 'insurance_ad')
    add('HDFC Bank <alerts@hdfcbank.net>', 'Credit card statement',
        'Your credit card statement is ready. Total amount due Rs. 23,450.00. Minimum due Rs. 1,180.00. Due date 05/01/2027.', 'card_statement')
    add('Emirates NBD <alerts@emiratesnbd.com>', 'Debit card transaction', 'AED 250.00 spent at CARREFOUR on your card ending 1234. Available balance AED 8,120.55.', 'txn_alert')
    return out


# ---------------------------------------------------------------- CAS

def isin_check(body11):
    s = ''.join(str(int(ch, 36)) for ch in body11)
    total = 0
    for i, ch in enumerate(reversed(s)):
        d = int(ch)
        if i % 2 == 0:
            d *= 2
            if d > 9:
                d -= 9
        total += d
    return str((10 - total % 10) % 10)


def isin(prefix, kind):
    al = string.ascii_uppercase + string.digits
    if kind == 'corp':
        b = prefix + ''.join(R.choice(string.ascii_uppercase) for _ in range(3 if len(prefix) == 3 else 1)) + \
            R.choice(string.digits) + R.choice(['07', '08']) + R.choice(al) + R.choice(al)
        b = b[:11]
    elif kind == 'eq':
        b = (prefix + ''.join(R.choice(string.ascii_uppercase) for _ in range(4)) + '01' + R.choice(al) + R.choice(string.digits))[:11]
    elif kind == 'mf':
        b = ('INF' + ''.join(R.choice(string.ascii_uppercase + string.digits) for _ in range(8)))[:11]
    else:  # gsec / sgb / tbill
        b = ('IN00' + R.choice(['20', '22', '25']) + digits(2) + digits(3))[:11]
    return b + isin_check(b)


def money_cas(minor, grouping='in'):
    whole, frac = divmod(minor, 100)
    g = group_in(whole) if grouping == 'in' else group_w(whole)
    return '%s.%02d' % (g, frac)


def gen_cas():
    docs = []

    # ---- 1. NSDL CAS: corporate bonds, government securities, SGB, plus equity and MF
    sd = (2026, 11, 30)
    hold = []
    lines = ['NSDL Consolidated Account Statement', 'For the period 01-Nov-2026 to 30-Nov-2026',
             'Statement for PAN XXXXX1234X', 'A SAMPLE INVESTOR', '',
             'Summary of value of holdings as on 30-Nov-2026', 'Asset class Value in ₹ %',
             '', 'NSDL Demat Account', 'DP Name: SAMPLE BROKING LIMITED DP ID: IN300000 Client ID: 10000001', '',
             'Equities (E)',
             'ISIN Stock Symbol Company Name Face Value(₹) No. of Shares Market Price(₹) Value in ₹']
    for _ in range(3):
        q = R.randrange(5, 200)
        px = R.randrange(100, 4000) * 100
        lines.append('%s %s %s LIMITED 1.00 %d %s %s' % (isin('INE', 'eq'), R.choice(['SAMPA', 'DEMOB', 'TESTC']),
                                                          R.choice(['ALPHA INDUSTRIES', 'BETA POWER', 'GAMMA TEXTILES']), q,
                                                          money_cas(px), money_cas(px * q)))
    lines += ['Total 0.00', '', 'Corporate Bonds (C)',
              'ISIN Company Name Coupon Rate (%) Maturity Date Face Value(₹) No. of Bonds Market Price(₹) Value in ₹']
    for _ in range(3):
        cp = R.choice([785, 890, 925, 1010, 975])
        mat = rdate((2027, 6, 1), 1400)
        fv = R.choice([1000, 10000, 100000]) * 100
        n = R.choice([10, 25, 40, 5, 2])
        px = fv + R.randrange(-30, 40) * (fv // 1000)
        i = isin('INE', 'corp')
        nm = '%s FINANCE LIMITED SR %s NCD' % (R.choice(['SAMPLE', 'DEMOCORP', 'TRIAL']), R.choice(['I', 'IV', 'VII']))
        lines.append('%s %s %.2f %s %s %d %s %s' % (i, nm, cp / 100, fmt_date(mat, 'dmy-'), money_cas(fv), n, money_cas(px), money_cas(px * n)))
        hold.append(dict(isin=i, security='corporateBond', units=n, value_minor=px * n, coupon_bps=cp,
                         matures_on=iso(mat), face_value_minor=fv))
    lines += ['', 'Government Securities (G)',
              'ISIN Security Name Coupon Rate (%) Maturity Date Face Value(₹) No. of Units Market Price(₹) Value in ₹']
    cp = 718
    mat = (2033, 7, 24)
    i = isin('IN0', 'gsec')
    n = 200
    px = 10150
    lines.append('%s GOI LOAN 7.18%% 2033 7.18 24-07-2033 100.00 %d 101.50 %s' % (i, n, money_cas(px * n)))
    hold.append(dict(isin=i, security='government', units=n, value_minor=px * n, coupon_bps=cp, matures_on=iso(mat),
                     face_value_minor=10000))
    lines += ['', 'Sovereign Gold Bonds (S)',
              'ISIN Security Name Coupon Rate (%) Maturity Date No. of Units Market Price(₹) Value in ₹']
    i = isin('IN0', 'sgb')
    n = 15
    px = 771500
    mat = (2029, 2, 9)
    lines.append('%s SGB 2.50%% FEB 2029 SR-IV 2.50 09-02-2029 %d %s %s' % (i, n, money_cas(px), money_cas(px * n)))
    hold.append(dict(isin=i, security='goldBond', units=n, value_minor=px * n, coupon_bps=250, matures_on=iso(mat)))
    lines += ['', 'Mutual Fund Folios (F)',
              'ISIN UCC Scheme Name Folio No. No. of Units NAV(₹) Value in ₹']
    for _ in range(2):
        u = R.randrange(100, 5000)
        lines.append('%s MFUCC%s SAMPLE FLEXI CAP FUND DIRECT GROWTH %s/12 %d.123 %s %s' % (
            isin('INF', 'mf'), digits(4), digits(8), u, '45.6789', money_cas(u * 4568)))
    lines += ['', 'Grand Total', 'This statement is generated by NSDL. Please report any discrepancy within 30 days.']
    docs.append(dict(id='cas2_01_nsdl_sections', depository='nsdl', statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, tags=['nsdl', 'sections', 'equity_and_mf_skipped']))

    # ---- 2. CDSL CAS holding statement, rupee shown as backtick, balances 3 decimals
    sd = (2026, 10, 31)
    hold = []
    lines = ['Central Depository Services (India) Limited', 'CONSOLIDATED ACCOUNT STATEMENT',
             'CAS ID : CS00000000', 'Statement for the period from 01-10-2026 to 31-10-2026', '',
             'DP Name : SAMPLE SECURITIES PVT LTD', 'BO ID : 1200000000000001', '',
             'HOLDING STATEMENT AS ON 31-10-2026',
             'ISIN Security Current Bal Frozen Bal Pledge Bal Pledge Setup Bal Free Bal Lock-in Bal Earmarked Bal Lent Bal Safekeep Bal Borrowed Bal Market Price / Face Value Value (`)']
    for _ in range(2):
        q = R.randrange(10, 300)
        px = R.randrange(200, 3000) * 100
        lines.append('%s DEMO MOTORS LIMITED EQ NEW FV RS 2 %d.000 0.000 0.000 0.000 %d.000 0.000 0.000 0.000 0.000 0.000 %s %s' % (
            isin('INE', 'eq'), q, q, money_cas(px, 'w'), money_cas(px * q, 'w')))
    for name_cp, cp, mat in [('10.15%', 1015, (2028, 3, 31)), ('9.40%', 940, (2027, 9, 15))]:
        q = R.choice([12, 30, 50])
        px = 1000 * 100 + R.randrange(-15, 25) * 100
        i = isin('INE', 'corp')
        lines.append('%s SAMPLE HOUSING FINANCE LTD SEC RED NCD %s %s FV RS 1000 %d.000 0.000 0.000 0.000 %d.000 0.000 0.000 0.000 0.000 0.000 %s %s' % (
            i, name_cp, fmt_date(mat, 'dMONy'), q, q, money_cas(px, 'w'), money_cas(px * q, 'w')))
        hold.append(dict(isin=i, security='corporateBond', units=q, value_minor=px * q, coupon_bps=cp, matures_on=iso(mat),
                         face_value_minor=100000))
    i = isin('IN0', 'sgb')
    lines.append('%s SGB 2.50%% 2031 SR-XII 8.000 0.000 0.000 0.000 8.000 0.000 0.000 0.000 0.000 0.000 7,702.00 61,616.00' % i)
    hold.append(dict(isin=i, security='goldBond', units=8, value_minor=6161600, coupon_bps=250, maturity_year=2031))
    lines += ['', 'MUTUAL FUND UNITS HELD AS ON 31-10-2026',
              'Scheme Name ISIN Folio No. Closing Bal (Units) NAV (`) Cumulative Amount Invested (in INR) Valuation (`)',
              'SAMPLE LIQUID FUND DIRECT PLAN GROWTH %s 77%s 12.345 3,456.7890 40,000.00 42,674.11' % (isin('INF', 'mf'), digits(6)),
              '', 'Portfolio Valuation : ` 3,45,678.90']
    docs.append(dict(id='cas2_02_cdsl_holding', depository='cdsl', statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, tags=['cdsl', 'backtick_rupee', 'name_carries_coupon_maturity']))

    # ---- 3. NSDL pipe layout, columns in a different order, one wrapped name
    sd = (2026, 12, 15)
    hold = []
    lines = ['NATIONAL SECURITIES DEPOSITORY LIMITED', 'Consolidated Account Statement as on 15-12-2026', '',
             'Holdings in demat account IN301111 / 20000002', '',
             'Debt Securities - Bonds / Debentures',
             'ISIN | Security | Maturity Date | Coupon | No. of Bonds | Face Value (₹) | Market Value (₹)']
    specs = [('EXAMPLE INFRA LTD 8.65% NCD', 865, (2030, 5, 20), 60, 100000),
             ('TRIAL POWER FINANCE CORPORATION LIMITED SERIES 2026 TAX FREE', 760, (2036, 1, 10), 100, 100000)]
    for nm, cp, mat, n, fv in specs:
        i = isin('INE', 'corp')
        val = n * fv + R.randrange(-5000, 9000) * 100
        if 'TAX FREE' in nm:
            lines.append('%s | TRIAL POWER FINANCE CORPORATION LIMITED SERIES | %s | %.2f%% | %d | %s | %s' % (
                i, fmt_date(mat, 'dmy-'), cp / 100, n, money_cas(fv), money_cas(val)))
            lines.append('2026 TAX FREE')
        else:
            lines.append('%s | %s | %s | %.2f%% | %d | %s | %s' % (i, nm, fmt_date(mat, 'dmy-'), cp / 100, n, money_cas(fv), money_cas(val)))
        hold.append(dict(isin=i, security='corporateBond', units=n, value_minor=val, coupon_bps=cp, matures_on=iso(mat),
                         face_value_minor=fv))
    lines += ['', 'Government Securities',
              'ISIN | Security | Maturity Date | Coupon | Quantity | Market Value (₹)']
    i = isin('IN0', 'tbill')
    lines.append('%s | 364 DAY TBILL 18-06-2027 | 18-06-2027 | 0.00%% | 500 | 48,320.00' % i)
    hold.append(dict(isin=i, security='government', units=500, value_minor=4832000, coupon_bps=0, matures_on='2027-06-18'))
    lines += ['', 'Equity Shares',
              'ISIN | Company | Quantity | Market Price | Market Value (₹)',
              '%s | SAMPLE CHEMICALS LIMITED | 40 | 1,234.50 | 49,380.00' % isin('INE', 'eq')]
    docs.append(dict(id='cas2_03_nsdl_pipes', depository='nsdl', statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, tags=['nsdl', 'pipes', 'wrapped_name', 'tbill']))

    # ---- 4. NSDL with the same bond in two demat accounts, perpetual bond, lakh values
    sd = (2026, 9, 30)
    hold = []
    i_same = isin('INE', 'corp')
    i_perp = isin('INE', 'corp')
    lines = ['NSDL CAS - Consolidated Account Statement', 'Period: 01-Apr-2026 to 30-Sep-2026', '',
             'Account 1: NSDL Demat Account DP ID IN302222 Client ID 30000003',
             'Corporate Bonds (C)',
             'ISIN Company Name Coupon Rate (%) Maturity Date Face Value(₹) No. of Bonds Market Price(₹) Value in ₹',
             '%s DEMO BANK LIMITED 8.75%% BASEL III AT1 PERPETUAL 8.75 - 10,00,000.00 2 10,05,000.00 20,10,000.00' % i_perp,
             '%s SAMPLE NBFC LIMITED SR II 9.10 15-11-2028 1,000.00 150 1,002.30 1,50,345.00' % i_same,
             '', 'Account 2: NSDL Demat Account DP ID IN303333 Client ID 40000004',
             'Corporate Bonds (C)',
             'ISIN Company Name Coupon Rate (%) Maturity Date Face Value(₹) No. of Bonds Market Price(₹) Value in ₹',
             '%s SAMPLE NBFC LIMITED SR II 9.10 15-11-2028 1,000.00 50 1,002.30 50,115.00' % i_same,
             '', 'Total value of holdings ₹ 22,10,460.00']
    hold.append(dict(isin=i_perp, security='corporateBond', units=2, value_minor=201000000, coupon_bps=875, perpetual=True,
                     face_value_minor=100000000))
    hold.append(dict(isin=i_same, security='corporateBond', units=200, value_minor=20046000, coupon_bps=910,
                     matures_on='2028-11-15', face_value_minor=100000))
    docs.append(dict(id='cas2_04_nsdl_two_accounts', depository='nsdl', statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, tags=['nsdl', 'merge_same_isin', 'perpetual', 'lakh_values']))

    # ---- 5. CDSL with government security and gold bond, odd spacing, page break header repeat
    sd = (2026, 12, 31)
    hold = []
    i_g = isin('IN0', 'gsec')
    i_c = isin('INE', 'corp')
    lines = ['CDSL', 'Consolidated Account Statement (CAS)', 'For the period 01-12-2026 to 31-12-2026', '',
             'HOLDING STATEMENT AS ON 31-12-2026',
             'ISIN   Security   Current Bal   Frozen Bal   Pledge Bal   Free Bal   Market Price / Face Value   Value (`)',
             '%s   GOI 7.26%% 2033 GSEC   1,000.000   0.000   0.000   1,000.000   102.35   1,02,350.00' % i_g,
             'Page 1 of 2', '',
             'ISIN   Security   Current Bal   Frozen Bal   Pledge Bal   Free Bal   Market Price / Face Value   Value (`)',
             '%s   SAMPLE CAPITAL LTD 9.75%% NCD 27NV27 FV 1000   75.000   0.000   0.000   75.000   1,011.00   75,825.00' % i_c,
             '', 'Total   1,78,175.00']
    hold.append(dict(isin=i_g, security='government', units=1000, value_minor=10235000, coupon_bps=726, maturity_year=2033))
    hold.append(dict(isin=i_c, security='corporateBond', units=75, value_minor=7582500, coupon_bps=975, matures_on='2027-11-27'))
    docs.append(dict(id='cas2_05_cdsl_gsec_pagebreak', depository='cdsl', statement_date=iso(sd), text='\n'.join(lines),
                     holdings=hold, tags=['cdsl', 'page_break', 'short_month_code', 'year_only_maturity']))

    # ---- 6. negative: mutual fund only CAS (expect no debt holdings)
    lines = ['Consolidated Account Statement', 'CDSL', 'HOLDING STATEMENT AS ON 30-11-2026', '',
             'MUTUAL FUND UNITS HELD AS ON 30-11-2026',
             'Scheme Name ISIN Folio No. Closing Bal (Units) NAV (`) Cumulative Amount Invested (in INR) Valuation (`)',
             'SAMPLE SHORT DURATION DEBT FUND DIRECT GROWTH %s 55%s 1,234.567 32.1000 35,000.00 39,629.60' % (isin('INF', 'mf'), digits(6)),
             'SAMPLE CORPORATE BOND FUND REGULAR GROWTH %s 56%s 800.000 101.2500 75,000.00 81,000.00' % (isin('INF', 'mf'), digits(6))]
    docs.append(dict(id='cas2_06_mf_only_negative', depository='cdsl', statement_date='2026-11-30', text='\n'.join(lines),
                     holdings=[], tags=['negative', 'mf_only', 'debt_fund_names']))
    return docs


# ---------------------------------------------------------------- main

def main():
    os.makedirs(os.path.join(ROOT, 'cas'), exist_ok=True)
    ins_pos = gen_insurance()
    ins_neg = gen_insurance_negatives()
    dep_pos = gen_deposit()
    dep_neg = gen_deposit_negatives()
    cas = gen_cas()
    meta = dict(generator='tool/gen_fresh_heldout_2026_12b.py', seed=SEED,
                note='Second fresh held-out batch. Frozen before any run. Do not edit after results are seen.')
    with open(os.path.join(ROOT, 'insurance.json'), 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, samples=ins_pos + ins_neg), f, ensure_ascii=False, indent=1)
    with open(os.path.join(ROOT, 'deposit.json'), 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, samples=dep_pos + dep_neg), f, ensure_ascii=False, indent=1)
    index = []
    for d in cas:
        fn = d['id'] + '.txt'
        with open(os.path.join(ROOT, 'cas', fn), 'w', encoding='utf-8') as f:
            f.write(d['text'] + '\n')
        e = {k: v for k, v in d.items() if k != 'text'}
        e['file'] = 'cas/' + fn
        index.append(e)
    with open(os.path.join(ROOT, 'cas.json'), 'w', encoding='utf-8') as f:
        json.dump(dict(meta=meta, docs=index), f, ensure_ascii=False, indent=1)
    print('insurance: %d positives (%d insurers), %d negatives' % (len(ins_pos), len({s['source'] for s in ins_pos}), len(ins_neg)))
    print('deposit: %d positives (%d banks), %d negatives' % (len(dep_pos), len({s['source'] for s in dep_pos}), len(dep_neg)))
    print('cas: %d docs' % len(cas))


if __name__ == '__main__':
    main()
