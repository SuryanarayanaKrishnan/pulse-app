"""Trains the small model that weighs a bank message: did money move, and
which way (lib/core/engine/message_sense.dart). Made-up samples only (#706).

  python3 tool/train_message_sense.py --before 36 --test 36   # honest score
  python3 tool/train_message_sense.py --write                 # all samples

A word and its neighbours vote for "nothing moved", "out" or "in". Names of
people, banks and accounts, amounts and dates are masked first, so what is
learned is how banks put things and not who was paid.
"""
import argparse, base64, collections, glob, json, os, re, zlib
import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
SIZE = 1 << 15
BANKS = (r"emirates nbd|emirates islamic|mashreq neo|mashreq|first abu dhabi bank|fab|adcb|"
         r"abu dhabi commercial bank|dib|dubai islamic bank|adib|rakbank|cbd|commercial bank of dubai|"
         r"hsbc uae|hsbc uk|hsbc|sharjah islamic bank|sib|standard chartered|wio bank|wio|liv|ajman bank|"
         r"nbf|al hilal|dubai first|citibank|citi|hdfc bank|icici bank|sbi|state bank of india|axis bank|"
         r"kotak mahindra bank|kotak bank|kotak|federal bank|idfc first bank|canara bank|enbd")
A = re.ASCII
GREET = re.compile(r"\b(?:dear|hi|hello|hey|assalamu alaikum)\b[^,!:\n]{0,40}[,!:]", re.I | A)
BANK = re.compile(r"\b(?:" + BANKS + r")\b", re.I | A)
RUN = re.compile(r"\b[A-Z][A-Za-z.&']+(?: +[A-Z][A-Za-z.&']+){1,5}", A)
ACCT = re.compile(r"[x*#\u2022\u00b7]{2,}[ \-]?\d*|\b\d*[x*#\u2022]+\d+", A)
CCY = r"aed|inr|rs\.?|usd|eur|gbp|dhs?\.?|\u20b9|sar"
AMT = re.compile(r"(?:" + CCY + r") ?-?\d[\d,]*(?:\.\d+)?|\b\d[\d,]*(?:\.\d+)? ?(?:aed|inr|usd|eur|gbp)\b", A)
NUM = re.compile(r"\d[\d,./:\-]*", A)
TOK = re.compile(r"[a-z']+|[.!?:+\-]|[A-Z]+")


def words(text, common):
    t = re.sub(r"[ \t\r\n\u00a0]+", " ", text.replace('\u2019', "'"))
    t = GREET.sub(' ', t)
    t = BANK.sub(' bankname ', t)
    t = RUN.sub(lambda m: m[0] if any(w.lower() in common for w in m[0].split()) else ' somename ', t)
    t = t.lower()
    t = ACCT.sub(' ACCT ', t)
    t = AMT.sub(' AMT ', t)
    t = NUM.sub(' N ', t)
    return TOK.findall(t)


def features(text, common):
    w = words(text, common)
    s = set()
    for i, a in enumerate(w):
        s.add('u ' + a)
        if i + 1 < len(w):
            s.add('b ' + a + ' ' + w[i + 1])
    if 'AMT' in w:
        i = w.index('AMT')
        for k in range(max(0, i - 6), min(len(w), i + 7)):
            s.add(('l ' if k < i else 'r ') + w[k])
    for a in w[:8]:
        s.add('f ' + a)
    return np.array(sorted({zlib.crc32(x.encode()) % SIZE for x in s}), dtype=int)


ELSEWHERE = re.compile(r"statement|exchange|remit|lulu|wise|money.s on|converted it|they receive|beneficiary gets", re.I)


def load():
    """(set number, kind, text, 0 nothing | 1 out | 2 in, id)"""
    out = []
    for f in sorted(glob.glob(os.path.join(ROOT, 'test/fixtures/transfers_heldout_*/*.json'))):
        n = int(re.search(r'heldout_(\d+)', f)[1])
        k = os.path.basename(f)
        if k not in ('alerts.json', 'moves.json'):
            continue
        for c in json.load(open(f))['cases']:
            if k == 'alerts.json':
                y = 0 if not c.get('expect') else 1 if c['expect']['direction'] == 'debit' else 2
                t = c['text']
                if c.get('subject'):
                    t = c['subject'] + '. ' + t
                out.append((n, 'alert', t, y, c['id']))
                continue
            acc = {a[0]: a for a in c['accounts']}
            for m in c['messages']:
                t, ways = m['text'], set()
                if ELSEWHERE.search(t):
                    continue
                nums = {float(x.replace(',', '')) for x in re.findall(r'\d[\d,]*(?:\.\d+)?', t)}
                for r in c['expect']['rows']:
                    if acc[r['account']][3][-3:] in t and r['amount_minor'] / 100 in nums:
                        ways.add(r['direction'])
                if len(ways) == 1:
                    if m.get('subject'):
                        t = m['subject'] + '. ' + t
                    out.append((n, 'story', t, 1 if ways == {'debit'} else 2, c['id']))
    # Freely worded messages, so it does not lean on a few banks' phrases.
    for f in sorted(glob.glob(os.path.join(ROOT, 'test/fixtures/message_sense/*.jsonl'))):
        for i, l in enumerate(open(f)):
            d = json.loads(l)
            t = d['text']
            if d.get('subject'):
                t = d['subject'] + '. ' + t
            out.append((0, 'wide', t, ('none', 'out', 'in').index(d['label']), '%s%d' % (os.path.basename(f), i)))
    return out


def common_words(rows):
    c = collections.Counter()
    for r in rows:
        if r[1] == 'alert':
            c.update(set(re.findall(r'\b[a-z]{3,}\b', r[2])))
    return {w for w, n in c.items() if n >= 8}


def train(xs, ys, epochs=10, rate=.5):
    w, bias, seen = np.zeros((SIZE, 3)), np.zeros(3), np.full(SIZE, .1)
    mean = np.zeros((SIZE, 3))
    rng, order = np.random.default_rng(1), np.arange(len(xs))
    for e in range(epochs):
        rng.shuffle(order)
        for i in order:
            x, y = xs[i], ys[i]
            v = 1 / np.sqrt(len(x))
            z = w[x].sum(0) * v + bias
            p = np.exp(z - z.max())
            p /= p.sum()
            p[y] -= 1
            if y == 2:
                p *= 1.5
            seen[x] += v * v * (p @ p)
            w[x] -= (rate / np.sqrt(seen[x]))[:, None] * (p * v)[None, :]
            bias -= .01 * p
        # The mean of the last rounds is steadier than the last one.
        if e >= epochs // 2:
            mean += w / (epochs - epochs // 2)
    return mean, bias


def weigh(w, bias, x):
    z = w[x].sum(0) / np.sqrt(len(x)) + bias
    p = np.exp(z - z.max())
    return p / p.sum()


def pack(w, bias, common):
    """Three signed bytes a slot, and the scale they share."""
    w = w - w.mean(1, keepdims=True)
    scale = np.abs(w).max() / 127
    q = np.clip(np.round(w / scale), -127, 127).astype(np.int8)
    b64 = base64.b64encode(zlib.compress(q.tobytes(), 9)).decode()
    lines = '\n'.join("    '%s'" % b64[i:i + 72] for i in range(0, len(b64), 72))
    text = ('// Written by tool/train_message_sense.py from made-up samples. Do not edit.\n'
            'const senseScale = %r;\nconst senseBias = [%s];\n' % (float(scale), ', '.join('%.6f' % b for b in bias)) +
            'const senseWeights =\n%s;\n' % lines +
            "const senseCommon =\n%s;\n" % '\n'.join(
                "    '%s '" % ' '.join(sorted(common)[i:i + 8]) for i in range(0, len(common), 8)))
    return text


if __name__ == '__main__':
    a = argparse.ArgumentParser()
    a.add_argument('--before', type=int, default=10 ** 6)
    a.add_argument('--test', type=int, nargs='*', default=[])
    a.add_argument('--write', nargs='?', const=os.path.join(ROOT, 'lib/core/engine/message_sense_weights.dart'))
    a.add_argument('--show', action='store_true')
    a = a.parse_args()
    rows = load()
    known = [r for r in rows if r[0] < a.before]
    common = common_words(known)
    w, bias = train([features(r[2], common) for r in known], [r[3] for r in known])
    if a.write:
        s = pack(w, bias, common)
        open(a.write, 'w').write(s)
        print('wrote', len(s), 'bytes from', len(known), 'samples')
    for n in a.test:
        t = [r for r in rows if r[0] == n]
        p = np.array([weigh(w, bias, features(r[2], common)) for r in t])
        y = np.array([r[3] for r in t])
        way = p[:, 1:].argmax(1) + 1
        print('set', n, 'messages', len(t), '| moved', int((y > 0).sum()), 'missed', int(((p.argmax(1) == 0) & (y > 0)).sum()),
              'wrong way', int((way != y)[y > 0].sum()), '| nothing moved', int((y == 0).sum()), 'picked up', int(((p.argmax(1) > 0) & (y == 0)).sum()))
        if a.show:
            for r, q in zip(t, p):
                if q.argmax() != r[3]:
                    print('  ', r[4], r[3], np.round(q, 2), r[2][:150].replace('\n', ' '))
