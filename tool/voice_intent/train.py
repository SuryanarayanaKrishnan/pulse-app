# -*- coding: utf-8 -*-
"""Trains the voice intent net and writes assets/voice_intent/intent.bin.
usage: train.py SENTENCES.jsonl FEATURES.bin [--out FILE] [--cv] [--dims N] [--hidden N] [--epochs N] [--seed N]
--cv holds out whole phrase lines (no phrasing seen in training) and reports on them."""
import argparse, collections, json, os, struct
os.environ.setdefault('OPENBLAS_NUM_THREADS', '2')
import numpy as np
import scipy.sparse as sp
SENSES = 'expense income settleIn settleOut transfer bill split correct delete ask open change cancel none'.split()
TOPICS = 'spend budget bill_due best_card subscriptions goals net_worth cashback recent afford owed income other'.split()
KEY = {'settle_in': 'settleIn', 'settle_out': 'settleOut'}

def load(js, fb, dims):
    rows = [json.loads(l) for l in open(js, encoding='utf-8')][1:]
    raw = np.fromfile(fb, dtype=np.int32); ptr = [0]; idx = []; i = 0
    while i < len(raw):
        n = raw[i]; x = np.unique(raw[i + 1:i + 1 + n] & (dims - 1)); idx.append(x); ptr.append(ptr[-1] + len(x)); i += 1 + n
    assert len(idx) == len(rows)
    X = sp.csr_matrix((np.ones(ptr[-1], np.float32), np.concatenate(idx), ptr), shape=(len(rows), dims))
    y = np.array([SENSES.index(KEY.get(r['intent'], r['intent'])) for r in rows])
    t = np.array([TOPICS.index(r['topic']) if r['topic'] else -1 for r in rows])
    return rows, X, y, t
def norm(X):
    n = np.maximum(1, np.asarray(X.sum(1)).ravel()); return sp.diags(1 / np.sqrt(n)).dot(X).tocsr().astype(np.float32)
def softmax(z): z = z - z.max(1, keepdims=True); e = np.exp(z); return e / e.sum(1, keepdims=True)

class Adam:
    def __init__(s, ps, lr): s.p = ps; s.m = [np.zeros_like(p) for p in ps]; s.v = [np.zeros_like(p) for p in ps]; s.t = 0; s.lr = lr
    def step(s, gs, lr):
        s.t += 1; a = lr * np.sqrt(1 - .999 ** s.t) / (1 - .9 ** s.t)
        for p, m, v, g in zip(s.p, s.m, s.v, gs):
            m *= .9; m += .1 * g; v *= .999; v += .001 * g * g; p -= a * m / (np.sqrt(v) + 1e-8)

def train(X, y, t, w, dims, H, epochs, seed, drop=.35, smooth=.05, l2=2e-6, lr=4e-3, bs=256, log=None, labels=len(SENSES)):
    r = np.random.default_rng(seed); N = X.shape[0]
    E = (r.normal(0, .05, (dims, H))).astype(np.float32); b = np.full(H, .1, np.float32)
    V = r.normal(0, .3, (labels, H)).astype(np.float32); c = np.zeros(labels, np.float32)
    V2 = r.normal(0, .3, (len(TOPICS), H)).astype(np.float32); c2 = np.zeros(len(TOPICS), np.float32)
    opt = Adam([E, b, V, c, V2, c2], lr); steps = epochs * (N // bs); k = 0
    for ep in range(epochs):
        order = r.permutation(N); tot = 0
        for s in range(0, N - bs + 1, bs):
            q = order[s:s + bs]; B = X[q].copy()
            B.data = (r.random(len(B.data)) >= drop).astype(np.float32); B.eliminate_zeros(); B = norm(B)
            h0 = B @ E + b; h = np.maximum(h0, 0); hd = (r.random(h.shape) >= .1) / .9; h = (h * hd).astype(np.float32)
            Y = np.full((bs, labels), smooth / labels, np.float32); Y[np.arange(bs), y[q]] += 1 - smooth
            P = softmax(h @ V.T + c); W = w[q][:, None]; g = (P - Y) * W / bs
            a = (t[q] >= 0); Y2 = np.zeros((bs, len(TOPICS)), np.float32); Y2[a, t[q][a]] = 1
            P2 = softmax(h @ V2.T + c2); g2 = (P2 - Y2) * a[:, None] * W / bs
            dh = ((g @ V + g2 @ V2) * (h0 > 0) * hd).astype(np.float32)
            gs = [np.asarray(B.T @ dh) + l2 * E, dh.sum(0), g.T @ h + 1e-5 * V, g.sum(0), g2.T @ h + 1e-5 * V2, g2.sum(0)]
            opt.step(gs, lr * max(.03, 1 - k / steps)); k += 1
            tot += -np.log(P[np.arange(bs), y[q]] + 1e-9).mean()
        if log: log(ep, tot / (N // bs), (E, b, V, c, V2, c2))
    return E, b, V, c, V2, c2
def predict(m, X):
    E, b, V, c, V2, c2 = m; h = np.maximum(norm(X) @ E + b, 0); return softmax(h @ V.T + c), softmax(h @ V2.T + c2)
def quantise(m):
    E = m[0]; s = float(np.percentile(np.abs(E), 99.97)) / 127
    return s, np.clip(np.round(E / s), -127, 127).astype(np.int8)
def section(m, two=True):
    s, W = quantise(m); f = lambda a: [round(float(x), 5) for x in a]
    hs = [dict(v=[f(r) for r in m[2]], c=f(m[3]))] + ([dict(v=[f(r) for r in m[4]], c=f(m[5]))] if two else [])
    return dict(dims=W.shape[0], hidden=W.shape[1], scale=s, bias=f(m[1]), heads=hs), W.tobytes()
def save(m, tm, words, path, temp):
    a, wa = section(m); b, wb = section(tm, False)
    head = json.dumps(dict(senses=SENSES, topics=TOPICS, temp=temp, intent=a, tags=b, words=words), ensure_ascii=False).encode()
    head += b' ' * (-(8 + len(head)) % 4)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, 'wb').write(b'PVI2' + struct.pack('<I', len(head)) + head + wa + wb); print('wrote', path, os.path.getsize(path), 'bytes')

def load_tags(fb, dims):
    raw = np.fromfile(fb, dtype=np.int32); i = 0; lab = []; ptr = [0]; idx = []
    while i < len(raw):
        n = raw[i + 1]; x = np.unique(raw[i + 2:i + 2 + n] & (dims - 1)); lab.append(raw[i]); idx.append(x); ptr.append(ptr[-1] + len(x)); i += 2 + n
    return sp.csr_matrix((np.ones(ptr[-1], np.float32), np.concatenate(idx), ptr), shape=(len(lab), dims)), np.array(lab)
def train_tags(fb, dims, H, epochs, seed):
    """Labels: 0 no name, then first and further word of shop, thing, person, place."""
    X, y = load_tags(fb, dims); N = X.shape[0]; cut = N - N // 20
    m = train(X[:cut], y[:cut], np.full(cut, -1), np.ones(cut, np.float32), dims, H, epochs, seed, drop=.2, smooth=.02, bs=512, labels=9)
    pr = predict(m, X[cut:])[0].argmax(1); print('tagger: %d units, right on the last 5%%: %.4f, on names %.4f' % (N, (pr == y[cut:]).mean(), (pr == y[cut:])[y[cut:] > 0].mean()))
    return m

if __name__ == '__main__':
    p = argparse.ArgumentParser(); p.add_argument('js'); p.add_argument('fb'); p.add_argument('--out'); p.add_argument('--cv', action='store_true')
    p.add_argument('--dims', type=int, default=32768); p.add_argument('--hidden', type=int, default=32); p.add_argument('--epochs', type=int, default=8)
    p.add_argument('--seed', type=int, default=1); p.add_argument('--temp', type=float, default=1.0); p.add_argument('--show', type=int, default=0); p.add_argument('--drop', type=float, default=.35)
    p.add_argument('--tag_dims', type=int, default=32768); p.add_argument('--tag_hidden', type=int, default=32); p.add_argument('--tag_epochs', type=int, default=3)
    a = p.parse_args(); rows, X, y, t = load(a.js, a.fb, a.dims)
    src = np.array([r['src'] for r in rows]); lang = np.array([r['lang'] for r in rows])
    # each phrase line counts for the root of how many ways it can be said; each sense about the same
    n = collections.Counter(src); w = np.array([1 / np.sqrt(n[s]) for s in src]); cs = np.zeros(len(SENSES))
    np.add.at(cs, y, w); w = (w / cs[y] ** .6).astype(np.float32); w /= w.mean()
    if a.cv:
        r = np.random.default_rng(7); us = np.array(sorted(set(src))); held = set(r.permutation(us)[:len(us) // 6]); te = np.array([s in held for s in src])
        m = train(X[~te], y[~te], t[~te], w[~te], a.dims, a.hidden, a.epochs, a.seed, a.drop)
        P, P2 = predict(m, X[te]); pr = P.argmax(1); yt = y[te]; wt = w[te]
        print('unseen phrasings: %d lines, %d sentences' % (len(held), te.sum()))
        for l in ['en', 'hinglish', 'hi', 'ar', 'other', None]:
            q = lang[te] == l if l else np.ones(te.sum(), bool); ok = pr[q] == yt[q]
            mt = q & (t[te] >= 0) & (pr == yt); print('  %-9s sense %.3f (line weighted %.3f)  topic %.3f' % (l or 'all', ok.mean(), (ok * wt[q]).sum() / wt[q].sum(), (P2.argmax(1)[mt] == t[te][mt]).mean()))
        if a.show:
            bad = collections.defaultdict(list); rt = [x for x, z in zip(rows, te) if z]
            for x, pp, yy, c in zip(rt, pr, yt, P.max(1)):
                if pp != yy: bad[x['src'], SENSES[yy]].append((SENSES[pp], round(float(c), 2), x['text']))
            for k, v in sorted(bad.items(), key=lambda z: -len(z[1]) / n[z[0][0]])[:a.show]: print(k, '%d/%d' % (len(v), n[k[0]]), v[0])
    if a.out:
        m = train(X, y, t, w, a.dims, a.hidden, a.epochs, a.seed, a.drop)
        tm = train_tags(a.fb + '.tags', a.tag_dims, a.tag_hidden, a.tag_epochs, a.seed)
        save(m, tm, open(a.fb + '.words', encoding='utf-8').read(), a.out, a.temp)
