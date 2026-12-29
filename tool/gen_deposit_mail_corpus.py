#!/usr/bin/env python3
"""Generates the fixed deposit advice mail set (#555):
test/fixtures/deposit_mail/train.json and heldout.json.

Every case is SYNTHETIC: the senders are the banks' public mail domains, but
every amount, rate, date, deposit number and sentence below is made up from
a fixed seed. No real customer message, number or name is stored.

Layout of a case:
  id, source (bank key), country (AE | IN), from, subject, body (HTML or plain
  text, as the bank would send it), tag, and expect: null for a mail that is
  NOT a deposit advice (rate promotions, maturity reminders, loan offers,
  statements, interest certificates, interest credits, card alerts), else
  kind (opened | renewed | matured | closed), bank, principalMinor, currency,
  rateBps, startOn, maturesOn, tenureMonths, tenureDays, maturityAmountMinor,
  last4. A field the mail does not show is null.

The two files use different seeds, and the held-out file also draws on
wordings (labels, sentence frames, date and amount styles) the training file
never uses, so the held-out score says something about mails worded in a way
the rules were not tuned on.

Run: python3 tool/gen_deposit_mail_corpus.py
"""
import datetime as dt
import json
import pathlib
import random

OUT = pathlib.Path(__file__).resolve().parent.parent / 'test/fixtures/deposit_mail'

BANKS = {
    # key: (display bank name, From header, country, currency, sample word)
    'enbd': ('Emirates NBD', 'Emirates NBD <noreply@emiratesnbd.com>', 'AE', 'AED'),
    'adcb': ('ADCB', 'ADCB Alerts <adcb.alerts@adcb.com>', 'AE', 'AED'),
    'fab': ('First Abu Dhabi Bank', 'FAB <noreply@bankfab.com>', 'AE', 'AED'),
    'mashreq': ('Mashreq', 'Mashreq <MashreqAlerts@mashreq.com>', 'AE', 'AED'),
    'dib': ('Dubai Islamic Bank', 'Dubai Islamic Bank <alerts@dib.ae>', 'AE', 'AED'),
    'rakbank': ('RAKBANK', 'RAKBANK <alerts@rakbank.ae>', 'AE', 'AED'),
    'hdfc': ('HDFC Bank', 'HDFC Bank InstaAlerts <alerts@hdfcbank.net>', 'IN', 'INR'),
    'icici': ('ICICI Bank', 'ICICI Bank <customercare@icicibank.com>', 'IN', 'INR'),
    'sbi': ('State Bank of India', 'SBI <donotreply.sbiintouch@alerts.sbi.co.in>', 'IN', 'INR'),
    'axis': ('Axis Bank', 'Axis Bank <alerts@axisbank.com>', 'IN', 'INR'),
    'kotak': ('Kotak Mahindra Bank', 'Kotak Bank <bankalerts@kotak.com>', 'IN', 'INR'),
    'idfc': ('IDFC FIRST Bank', 'IDFC FIRST Bank <noreply@idfcfirstbank.com>', 'IN', 'INR'),
    'bajaj': ('Bajaj Finance', 'Bajaj Finance <fd@bajajfinserv.in>', 'IN', 'INR'),
}
ISLAMIC = {'dib'}

MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct',
          'Nov', 'Dec']
FULL = ['January', 'February', 'March', 'April', 'May', 'June', 'July',
        'August', 'September', 'October', 'November', 'December']


class Gen:
    def __init__(self, seed, heldout):
        self.r = random.Random(seed)
        self.held = heldout
        self.cases = []

    # ---- choices: the held-out set may use the last option of each pool, the
    # training set never does
    def pick(self, pool):
        if self.held:
            # lean on the unseen option, but not only on it
            return pool[-1] if self.r.random() < 0.5 else self.r.choice(pool)
        return self.r.choice(pool[:-1]) if len(pool) > 1 else pool[0]

    # ---- values
    def date_fmt(self, d, country):
        styles = (['{d:02d}-{m}-{y}', '{d:02d} {m} {y}', '{d:02d}/{mm:02d}/{y}',
                   '{D} {d}, {y}'] if country == 'AE' else
                  ['{d:02d}-{mm:02d}-{y}', '{d:02d}-{m}-{y}', '{d:02d}/{mm:02d}/{y}',
                   '{d:02d}.{mm:02d}.{y}', '{o} {D} {y}'])
        s = self.pick(styles)
        m = MONTHS[d.month - 1]
        if self.r.random() < 0.3 and '{m}' in s:
            m = m.upper()
        o = str(d.day) + ('th' if 11 <= d.day <= 13 else
                          {1: 'st', 2: 'nd', 3: 'rd'}.get(d.day % 10, 'th'))
        return s.format(d=d.day, mm=d.month, y=d.year, m=m, D=FULL[d.month - 1], o=o)

    def money(self, minor, cur, country):
        whole, frac = divmod(minor, 100)
        if country == 'IN' and self.r.random() < 0.7:
            s = str(whole)
            if len(s) > 3:
                head, tail = s[:-3], s[-3:]
                parts = []
                while len(head) > 2:
                    parts.insert(0, head[-2:])
                    head = head[:-2]
                if head:
                    parts.insert(0, head)
                s = ','.join(parts) + ',' + tail
        else:
            s = f'{whole:,}'
        if frac or self.r.random() < 0.6:
            s += f'.{frac:02d}'
        if cur == 'INR':
            mark = self.pick(['Rs.', 'INR', 'Rs', '₹'])
            return f'{mark} {s}' if mark != '₹' else f'₹{s}'
        if cur == 'AED':
            st = self.pick(['AED {s}', 'AED {s}', '{s} AED', 'Dhs {s}'])
            return st.format(s=s)
        return f'{cur} {s}'

    def masked(self, l4):
        return self.pick(['XXXXXXXX' + l4, 'XXXX' + l4, '****' + l4,
                          'xx' + l4, '...' + l4])

    def deposit(self, b):
        name, frm, country, cur = BANKS[b]
        if country == 'AE' and self.r.random() < 0.2:
            cur = 'USD'
        if country == 'AE':
            principal = self.r.choice([10_000, 25_000, 50_000, 75_000, 100_000,
                                       150_000, 250_000, 500_000]) * 100
            rate = self.r.choice([275, 300, 325, 350, 375, 400, 425, 450, 480, 515])
        else:
            principal = self.r.choice([25_000, 50_000, 100_000, 150_000, 200_000,
                                       250_000, 500_000, 1_000_000, 300_000]) * 100
            rate = self.r.choice([600, 650, 675, 700, 710, 725, 740, 750, 775, 805, 860])
        if self.r.random() < 0.15:
            principal += self.r.randrange(1, 99) * 100 + self.r.randrange(0, 99)
        start = dt.date(2025, 1, 1) + dt.timedelta(days=self.r.randrange(0, 700))
        tenure = self.r.choice([(3, 0), (6, 0), (12, 0), (12, 0), (24, 0), (36, 0),
                                (0, 90), (0, 181), (0, 400), (15, 0), (60, 0),
                                (0, 444)])
        months, days = tenure
        y, mo = divmod(start.month - 1 + months, 12)
        try:
            mat = dt.date(start.year + y, mo + 1, start.day)
        except ValueError:
            mat = dt.date(start.year + y, mo + 2, 1) - dt.timedelta(days=1)
        mat += dt.timedelta(days=days)
        years = (mat - start).days / 365
        mat_amt = round(principal * (1 + rate / 40000) ** (4 * years))
        l4 = f'{self.r.randrange(0, 10000):04d}'
        return dict(name=name, frm=frm, country=country, cur=cur, principal=principal,
                    rate=rate, start=start, mat=mat, months=months, days=days,
                    mat_amt=mat_amt, l4=l4)

    def tenure_txt(self, months, days):
        if days:
            return self.pick([f'{days} days', f'{days} Days', f'{days} D'])
        if months % 12 == 0:
            y = months // 12
            return self.pick([f'{y} Year' + ('s' if y > 1 else ''),
                              f'{months} Months',
                              f'{y} Yr' + ('s' if y > 1 else '')])
        return self.pick([f'{months} Months', f'{months} months',
                          f'{months // 12} Year {months % 12} Months' if months > 12
                          else f'{months} Mths'])

    def rate_txt(self, bps):
        p = f'{bps / 100:.2f}'
        return self.pick([f'{p}% p.a.', f'{p}%', f'{p} % per annum',
                          f'{p}% per annum'])

    # ---- body shells
    def html(self, rows, paras_before, paras_after, footer=True):
        out = ['<html><head><style>td{font-family:Arial}</style></head><body>',
               '<table><tr><td><img src="cid:logo"></td></tr></table>']
        out += [f'<p>{p}</p>' for p in paras_before]
        if rows:
            out.append('<table>')
            out += [f'<tr><td>{k}</td><td>{v}</td></tr>' for k, v in rows]
            out.append('</table>')
        out += [f'<p>{p}</p>' for p in paras_after]
        if footer:
            out.append('<p>This is a system generated mail. Please do not reply.</p>')
            out.append('<p>Grow your savings: Fixed Deposit rates up to 8.25% p.a. '
                       'for senior citizens. T&amp;C apply.</p>'
                       if self.r.random() < 0.5 else
                       '<p>Never share your OTP or PIN with anyone.</p>')
        out.append('</body></html>')
        return ''.join(out)

    def text(self, lines):
        return '\n'.join(lines)

    def add(self, b, subject, body, expect, tag):
        name, frm, country, cur = BANKS[b]
        self.cases.append({
            'id': f'{"h" if self.held else "t"}-{b}-{len(self.cases):04d}',
            'source': b, 'country': country, 'from': frm, 'subject': subject,
            'body': body, 'tag': tag, 'expect': expect})

    # ---- positives
    def advice(self, b, kind):
        d = self.deposit(b)
        r, c = self.r, d['country']
        islamic = b in ISLAMIC
        dep = ('Term Investment Deposit' if islamic else
               self.pick(['Fixed Deposit', 'Term Deposit', 'Fixed Deposit',
                          'Time Deposit']))
        acct = self.masked(d['l4'])
        money = lambda m: self.money(m, d['cur'], c)
        date = lambda x: self.date_fmt(x, c)
        rate_label = ('Expected Profit Rate' if islamic else
                      self.pick(['Interest Rate', 'Rate of Interest', 'ROI',
                                 'Rate of interest (p.a.)', 'Applicable Rate']))
        # which fields the mail shows
        show_start = r.random() < 0.85
        show_mat = r.random() < 0.8 or not show_start
        show_tenure = r.random() < 0.6 or not show_mat
        show_mat_amt = r.random() < 0.7
        show_rate = kind in ('opened', 'renewed') or r.random() < 0.6
        expect = {
            'kind': kind, 'bank': d['name'], 'principalMinor': d['principal'],
            'currency': d['cur'], 'rateBps': d['rate'] if show_rate else None,
            'startOn': d['start'].isoformat() if show_start else None,
            'maturesOn': d['mat'].isoformat() if show_mat else None,
            'tenureMonths': (d['months'] or None) if show_tenure else None,
            'tenureDays': (d['days'] or None) if show_tenure else None,
            'maturityAmountMinor': d['mat_amt'] if show_mat_amt else None,
            'last4': d['l4'],
        }
        if kind in ('matured', 'closed'):
            # proceeds paid out; a closure pays less than the full maturity sum
            if kind == 'closed':
                paid = d['principal'] + (d['mat_amt'] - d['principal']) // 3
                expect['maturityAmountMinor'] = paid if show_mat_amt else None
            else:
                paid = d['mat_amt']
        dep_no_label = self.pick(['Deposit Number', 'FD No.', 'Deposit Account No',
                                  'Deposit No', 'TD Account Number', 'Deposit Reference'])
        rows = [(dep_no_label, acct)]
        amt_label = self.pick(['Deposit Amount', 'Principal Amount', 'Principal',
                               'Amount', 'Deposit Value', 'Amount Deposited',
                               f'Deposit Amount ({d["cur"]})'])
        rows.append((amt_label, money(d['principal'])))
        if show_rate:
            rows.append((rate_label, self.rate_txt(d['rate'])))
        if show_start:
            rows.append((self.pick(['Value Date', 'Start Date', 'Date of Deposit',
                                    'Booking Date', 'Deposit Date', 'Effective Date']),
                         date(d['start'])))
        if show_tenure:
            rows.append((self.pick(['Tenure', 'Period', 'Tenor', 'Term', 'Duration']),
                         self.tenure_txt(d['months'], d['days'])))
        if show_mat:
            rows.append((self.pick(['Maturity Date', 'Due Date', 'Date of Maturity',
                                    'Matures On']), date(d['mat'])))
        prose = r.random() < 0.35
        bank = d['name']
        if kind == 'opened':
            if show_mat_amt:
                rows.append((self.pick(['Maturity Amount', 'Maturity Value',
                                        'Amount on Maturity', 'Expected Maturity Amount']),
                             money(d['mat_amt'])))
            if r.random() < 0.5:
                rows.append((self.pick(['Interest Payout', 'Interest Frequency',
                                        'Maturity Instruction', 'Payout Option']),
                             self.pick(['Cumulative', 'Quarterly',
                                        'Auto renew principal and interest',
                                        'Credit to account', 'Reinvestment'])))
            subject = self.pick([f'{dep} booking confirmation',
                                 f'Your {dep} has been opened',
                                 f'{dep} Advice',
                                 f'Confirmation: new {dep}',
                                 f'Your {dep} is booked successfully'])
            lead = self.pick([
                f'We are pleased to confirm that your {dep} has been booked successfully.',
                f'Your {dep} has been opened. The details are given below.',
                f'Thank you for placing a {dep} with {bank}. Your deposit has been created.',
                f'This is to confirm the booking of your {dep} as per the details below.',
                f'Congratulations! Your new {dep} with {bank} has been successfully created.',
                f'Your {dep} request is complete and the deposit is now active.'])
            if prose:
                bits = [f'Your {dep} number {acct} for {money(d["principal"])} has been '
                        + self.pick(['booked', 'opened', 'created', 'placed'])]
                if show_start:
                    bits.append(f' on {date(d["start"])}')
                if show_rate:
                    bits.append(f' at {self.rate_txt(d["rate"])}')
                if show_tenure:
                    bits.append(f' for {self.tenure_txt(d["months"], d["days"])}')
                bits.append('.')
                if show_mat:
                    bits.append(f' It will mature on {date(d["mat"])}')
                    bits.append(f' with a maturity amount of {money(d["mat_amt"])}.'
                                if show_mat_amt else '.')
                elif show_mat_amt:
                    bits.append(f' The maturity amount will be {money(d["mat_amt"])}.')
                lead, rows = ''.join(bits), []
        elif kind == 'renewed':
            if show_mat_amt:
                rows.append((self.pick(['Maturity Amount', 'Maturity Value',
                                        'Amount on Maturity', 'Expected Maturity Amount']),
                             money(d['mat_amt'])))
            subject = self.pick([f'{dep} renewal advice',
                                 f'Your {dep} has been renewed',
                                 f'{dep} Renewal Confirmation',
                                 f'Renewal of your {dep}',
                                 f'Your {dep} was auto renewed'])
            lead = self.pick([
                f'Your {dep} has matured and has been renewed as per your instructions.',
                f'We wish to inform you that your {dep} has been renewed.',
                f'Your {dep} was renewed successfully for a further period.',
                f'As instructed, your {dep} has been auto renewed. New deposit details:',
                f'Your matured {dep} has been rolled over and renewed on the terms below.'])
            if prose:
                bits = [f'Your {dep} {acct} has been renewed for {money(d["principal"])}']
                if show_rate:
                    bits.append(f' at {self.rate_txt(d["rate"])}')
                if show_start:
                    bits.append(f' from {date(d["start"])}')
                if show_mat:
                    bits.append(f' till {date(d["mat"])}')
                if show_tenure:
                    bits.append(f' (tenure {self.tenure_txt(d["months"], d["days"])})')
                bits.append('.')
                if show_mat_amt:
                    bits.append(f' Maturity amount: {money(d["mat_amt"])}.')
                lead, rows = ''.join(bits), []
        elif kind == 'matured':
            expect['rateBps'] = d['rate'] if show_rate else None
            if show_mat_amt:
                rows.append((self.pick(['Maturity Amount', 'Maturity Proceeds',
                                        'Amount Credited', 'Net Maturity Value']),
                             money(paid)))
            rows.append(('Credited to Account', self.masked(
                f'{self.r.randrange(0, 10000):04d}').replace('XXXXXXXX', 'XXXXXXXXXX')))
            subject = self.pick([f'{dep} Maturity Advice',
                                 f'Your {dep} has matured',
                                 f'{dep} maturity proceeds credited',
                                 f'Maturity of your {dep}',
                                 f'Your {dep} was paid on maturity'])
            lead = self.pick([
                f'Your {dep} has matured and the proceeds have been credited to your account.',
                f'We wish to inform you that your {dep} matured and has been closed on maturity.',
                f'The maturity proceeds of your {dep} have been credited.',
                f'Your {dep} reached maturity and was paid out as per your instructions.',
                f'Your {dep} has been paid on maturity to your linked account.'])
            if prose:
                bits = [f'Your {dep} {acct} of {money(d["principal"])} has matured']
                if show_mat:
                    bits.append(f' on {date(d["mat"])}')
                bits.append('.')
                if show_mat_amt:
                    bits.append(f' Maturity proceeds of {money(paid)} have been credited '
                                'to your account.')
                lead = ''.join(bits)
                rows = []
                if show_rate:
                    rows.append((rate_label, self.rate_txt(d['rate'])))
                if show_start:
                    rows.append(('Value Date', date(d['start'])))
                if show_tenure:
                    rows.append(('Tenure', self.tenure_txt(d['months'], d['days'])))
        else:  # closed before maturity
            if show_mat_amt:
                rows.append((self.pick(['Closure Proceeds', 'Amount Credited',
                                        'Net Amount Paid', 'Payout Amount']), money(paid)))
            subject = self.pick([f'{dep} closure advice',
                                 f'Your {dep} has been closed',
                                 f'Premature closure of {dep}',
                                 f'{dep} Closure Confirmation',
                                 f'Your {dep} was withdrawn before maturity'])
            lead = self.pick([
                f'As requested, your {dep} has been closed prematurely.',
                f'Your {dep} has been closed before maturity and the proceeds credited.',
                f'We confirm the premature closure of your {dep}.',
                f'Your {dep} was closed on your request. Details are below.',
                f'Your {dep} has been liquidated before its maturity date as requested.'])
            if prose:
                bits = [f'Your {dep} {acct} for {money(d["principal"])} has been closed '
                        'prematurely']
                if show_mat_amt:
                    bits.append(f' and {money(paid)} has been credited to your account')
                bits.append('.')
                lead = ''.join(bits)
                rows = []
                if show_rate:
                    rows.append((rate_label, self.rate_txt(d['rate'])))
                if show_start:
                    rows.append(('Value Date', date(d['start'])))
                if show_tenure:
                    rows.append(('Original Tenure', self.tenure_txt(d['months'], d['days'])))
                if show_mat:
                    rows.append(('Original Maturity Date', date(d['mat'])))
        greet = self.pick(['Dear Customer,', 'Dear Valued Customer,',
                           'Dear Sir/Madam,', 'Dear Client,'])
        after = [self.pick([f'Thank you for banking with {bank}.',
                            'For any queries, please call our 24x7 helpline.',
                            f'Regards, {bank}',
                            'Please keep this advice for your records.'])]
        if c == 'IN' and r.random() < 0.4:
            after.append('TDS will be deducted as per applicable rules if Form 15G/15H '
                         'is not submitted.')
        if r.random() < 0.3 and (c == 'IN' and b in ('hdfc', 'sbi', 'axis')):
            body = self.text([greet, lead] + [f'{k}: {v}' for k, v in rows] + after)
        else:
            body = self.html(rows, [greet, lead], after)
        self.add(b, subject, body, expect, kind)

    # ---- hard negatives
    def negative(self, b):
        name, frm, country, cur = BANKS[b]
        d = self.deposit(b)
        money = lambda m: self.money(m, d['cur'], country)
        date = lambda x: self.date_fmt(x, country)
        dep = 'Fixed Deposit'
        which = self.r.choice(['promo', 'promo2', 'reminder', 'loan_fd', 'loan', 'statement',
                           'certificate', 'interest_credit', 'card', 'rate_revision',
                           'failed', 'nudge'])
        rate = self.rate_txt(d['rate'] + 50)
        if which == 'promo':
            subj = self.pick([f'Earn up to {d["rate"] / 100:.2f}% p.a. on {dep}s!',
                              f'Special {dep} rates for a limited period',
                              f'Your money deserves more: book an FD at {rate}',
                              f'Lock in {rate} with our new {dep}'])
            body = self.html([('Tenure', '444 days'), ('Interest Rate', rate),
                              ('Minimum Amount', money(1_000_000))],
                             ['Dear Customer,',
                              f'Book a {dep} today and earn up to {rate}. '
                              'Open it in 2 minutes on the app.'],
                             ['Invest now. Offer valid till stocks last. T&amp;C apply.'])
        elif which == 'promo2':
            subj = self.pick(['Grow your savings safely', f'New {dep} rates are here',
                              'Make your money work harder', 'Senior citizen FD offer'])
            body = self.html([], ['Hello,',
                                  f'Open a {dep} with {name} at attractive rates up to '
                                  f'{rate}. Choose a tenure from 7 days to 10 years.',
                                  f'Example: a deposit of {money(10_000_000)} for 1 year '
                                  f'gives a maturity amount of {money(10_750_000)}.'],
                             ['Click here to book your FD now.'])
        elif which == 'reminder':
            subj = self.pick([f'Your {dep} is maturing soon',
                              f'{dep} maturity reminder',
                              f'Your FD is due for renewal'])
            body = self.html([('Deposit Number', self.masked(d['l4'])),
                              ('Principal Amount', money(d['principal'])),
                              ('Maturity Date', date(d['mat']))],
                             ['Dear Customer,',
                              f'Your {dep} will mature on {date(d["mat"])}. '
                              'Renew it now to keep earning, or update your maturity '
                              'instructions.'], ['Renew now on the app.'])
        elif which == 'loan_fd':
            subj = self.pick(['Instant loan against your Fixed Deposit',
                              'Need funds? Borrow against your FD',
                              'Overdraft against FD at low rates'])
            body = self.html([], ['Dear Customer,',
                                  f'Get an instant loan of up to 90% of your {dep} value '
                                  f'without breaking it. Interest from {rate}.'],
                             ['Apply now. T&amp;C apply.'])
        elif which == 'loan':
            subj = self.pick(['You are pre-approved for a personal loan',
                              'Personal loan at 10.49% p.a.',
                              'Your car loan offer is ready'])
            body = self.html([('Loan Amount', money(50_000_000)),
                              ('Interest Rate', '10.49% p.a.'), ('Tenure', '60 Months')],
                             ['Dear Customer,', 'You have a pre-approved loan offer. '
                              'Get funds credited in minutes.'], ['Apply now.'])
        elif which == 'statement':
            subj = self.pick(['Your account statement for November',
                              'e-Statement for your account',
                              'Consolidated statement of your deposits'])
            body = self.html([('Account Number', self.masked(d['l4'])),
                              ('Statement Period', f'{date(d["start"])} to {date(d["mat"])}'),
                              ('Closing Balance', money(d['principal']))],
                             ['Dear Customer,', 'Please find attached your statement of '
                              'account. The PDF is password protected.'],
                             ['Fixed Deposit summary is included in the statement.'])
        elif which == 'certificate':
            subj = self.pick(['Interest certificate for FY 2025-26',
                              'TDS certificate (Form 16A) for your deposits',
                              'Your FD interest certificate'])
            body = self.html([('Total interest paid', money(d['mat_amt'] - d['principal'])),
                              ('TDS deducted', money((d['mat_amt'] - d['principal']) // 10))],
                             ['Dear Customer,', f'Please find attached the interest '
                              f'certificate for your {dep}s for the financial year.'], [])
        elif which == 'interest_credit':
            subj = self.pick(['Interest credited to your account',
                              'Quarterly FD interest payout'])
            body = self.html([], ['Dear Customer,',
                                  f'Interest of {money(d["mat_amt"] - d["principal"])} '
                                  f'on your {dep} {self.masked(d["l4"])} has been credited '
                                  f'to your savings account on {date(d["start"])}.'], [])
        elif which == 'card':
            subj = 'Transaction alert on your credit card'
            body = self.html([], ['Dear Customer,',
                                  f'Your credit card ending {d["l4"]} was used for '
                                  f'{money(45_000)} at CARREFOUR on {date(d["start"])}.'],
                             ['Book an FD at up to 7.5% p.a. on the app.'])
        elif which == 'rate_revision':
            subj = self.pick(['Revision in Fixed Deposit interest rates',
                              'FD rates revised with effect from today'])
            body = self.html([('1 year', rate), ('2 years', self.rate_txt(d['rate'] + 25)),
                              ('3 years', self.rate_txt(d['rate']))],
                             ['Dear Customer,', f'Interest rates on {dep}s have been '
                              f'revised with effect from {date(d["start"])}.'],
                             ['Existing deposits are not affected.'])
        elif which == 'failed':
            subj = 'Fixed Deposit request could not be processed'
            body = self.html([], ['Dear Customer,',
                                  f'Your request to book a {dep} of {money(d["principal"])} '
                                  'could not be processed due to insufficient balance. '
                                  'No deposit was created.'], [])
        else:  # nudge
            subj = self.pick(['Idle balance in your account?',
                              'Sweep your savings into a deposit'])
            body = self.html([], ['Dear Customer,',
                                  f'You have {money(d["principal"])} lying idle. Book a '
                                  f'{dep} today and earn {rate}.'], ['Book now.'])
        self.add(b, subj, body, None, which)

    def run(self, per_kind, negs):
        for b in BANKS:
            for kind in ('opened', 'renewed', 'matured', 'closed'):
                for _ in range(per_kind):
                    self.advice(b, kind)
            for _ in range(negs):
                self.negative(b)
        return self.cases


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, seed, held, per_kind, negs in (('train', 555, False, 6, 12),
                                             ('heldout', 9555, True, 6, 12)):
        cases = Gen(seed, held).run(per_kind, negs)
        (OUT / f'{name}.json').write_text(
            json.dumps({'synthetic': True, 'generator': 'tool/gen_deposit_mail_corpus.py',
                        'cases': cases}, ensure_ascii=False, indent=1) + '\n')
        print(name, len(cases))


if __name__ == '__main__':
    main()
