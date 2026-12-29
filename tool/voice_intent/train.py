# -*- coding: utf-8 -*-
"""Trains the voice nets and writes assets/voice_intent/intent.bin.
usage: train.py SENTENCES.jsonl FEATURES.bin [--out FILE] [--without SET] [--score] ...
--without leaves a hand-written set out; --score reports on that set's own sentences."""
import argparse, collections, json, os, struct
os.environ.setdefault('OPENBLAS_NUM_THREADS', '1')
import numpy as np
import scipy.sparse as sp
SENSES = 'expense income settleIn settleOut transfer bill split correct delete ask open change cancel none'.split()
TOPICS = 'spend budget bill_due best_card subscriptions goals net_worth cashback recent afford owed income other'.split()
CATS = 'groceries dining transport shopping entertainment utilities telecom health travel education fixed_expenses other'.split()
KEY = {'settle_in': 'settleIn', 'settle_out': 'settleOut'}
at = lambda l, x: l.index(x) if x in l else -1

def csr(idx, dims):
    ptr = np.concatenate([[0], np.cumsum([len(x) for x in idx])])
    return sp.csr_matrix((np.ones(ptr[-1], np.float32), np.concatenate(idx), ptr), shape=(len(idx), dims))
def load(js, fb, dims):
    rows = [json.loads(l) for l in open(js, encoding='utf-8')][1:]
    raw = np.fromfile(fb, dtype=np.int32); idx = []; i = 0
    while i < len(raw): n = raw[i]; idx.append(np.unique(raw[i + 1:i + 1 + n] & (dims - 1))); i += 1 + n
    assert len(idx) == len(rows)
    return rows, csr(idx, dims)
def targets(rows):
    """One column of labels a head; -1 where nothing is known."""
    def many(r):
        if 'set' in r: return r.get('many', -1)
        return int('+' in r['src'].split(':compose:')[1]) if ':compose:' in r['src'] else -1
    y = np.array([[SENSES.index(KEY.get(r['intent'], r['intent'])), at(TOPICS, r['topic']), at(CATS, r['cat']), many(r)] for r in rows])
    y[y[:, 0] != 0, 2:] = -1
    return y
def norm(X):
    n = np.maximum(1, np.asarray(X.sum(1)).ravel()); return sp.diags(1 / np.sqrt(n)).dot(X).tocsr().astype(np.float32)
def softmax(z): z = z - z.max(1, keepdims=True); e = np.exp(z); return e / e.sum(1, keepdims=True)

class Adam:
    def __init__(s, ps): s.p = ps; s.m = [np.zeros_like(p) for p in ps]; s.v = [np.zeros_like(p) for p in ps]; s.t = 0
    def step(s, gs, lr):
        s.t += 1; a = np.float32(lr * np.sqrt(1 - .999 ** s.t) / (1 - .9 ** s.t))
        for p, m, v, g in zip(s.p, s.m, s.v, gs):
            m *= np.float32(.9); m += np.float32(.1) * g; v *= np.float32(.999); v += np.float32(.001) * g * g; p -= a * m / (np.sqrt(v) + np.float32(1e-8))

def train(X, Y, w, H, epochs, seed, sizes, drop=.35, hdrop=.1, smooth=.05, l2=2e-6, lr=4e-3, bs=256, soft=None, hw=None):
    """X rows of feature ids, Y a label column for each head of sizes."""
    r = np.random.default_rng(seed); N, dims = X.shape; hw = hw or [1.] * len(sizes)
    E = (r.normal(0, .05, (dims, H))).astype(np.float32); b = np.full(H, .1, np.float32)
    hs = [(r.normal(0, .3, (n, H)).astype(np.float32), np.zeros(n, np.float32)) for n in sizes]
    opt = Adam([E, b] + [p for h in hs for p in h]); per = N // bs; steps = epochs * per; k = 0
    for ep in range(epochs):
        order = r.permutation(N)
        for s in range(0, per * bs, bs):
            q = order[s:s + bs]; B = X[q]
            B.data = (r.random(len(B.data)) >= drop).astype(np.float32); B.eliminate_zeros(); B = norm(B)
            h0 = B @ E + b; hd = ((r.random(h0.shape) >= hdrop) / (1 - hdrop)).astype(np.float32); h = np.maximum(h0, 0) * hd
            dh = np.zeros_like(h); gs = []
            for j, (V, c) in enumerate(hs):
                a = np.flatnonzero(Y[q, j] >= 0)
                if len(a) == 0: gs += [np.zeros_like(V), np.zeros_like(c)]; continue
                T = np.full((len(a), len(c)), smooth / len(c), np.float32); T[np.arange(len(a)), Y[q[a], j]] += 1 - smooth
                if j == 0 and soft is not None:
                    so = soft[q[a]]; has = so.sum(1) > 0; T[has] = .6 * T[has] + .4 * so[has] / so[has].sum(1, keepdims=True)
                g = (softmax(h[a] @ V.T + c) - T) * (w[q[a]][:, None] * hw[j] / bs)
                dh[a] += g @ V; gs += [g.T @ h[a] + np.float32(1e-5) * V, g.sum(0)]
            dh *= (h0 > 0) * hd
            opt.step([np.asarray(B.T @ dh) + np.float32(l2) * E, dh.sum(0)] + gs, lr * max(.03, 1 - k / steps)); k += 1
    return E, b, hs
def predict(m, X):
    E, b, hs = m; h = np.maximum(norm(X) @ E + b, 0); return [softmax(h @ V.T + c) for V, c in hs]
def section(m):
    E, b, hs = m; s = float(np.percentile(np.abs(E), 99.97)) / 127; f = lambda a: [round(float(x), 5) for x in a]
    W = np.clip(np.round(E / s), -127, 127).astype(np.int8)
    return dict(dims=W.shape[0], hidden=W.shape[1], scale=s, bias=f(b), heads=[dict(v=[f(r) for r in V], c=f(c)) for V, c in hs]), W.tobytes()
def save(m, tm, words, path, temp):
    a, wa = section(m); b, wb = section(tm)
    head = json.dumps(dict(senses=SENSES, topics=TOPICS, cats=CATS, temp=temp, intent=a, tags=b, words=words), ensure_ascii=False).encode()
    head += b' ' * (-(8 + len(head)) % 4)
    os.makedirs(os.path.dirname(path) or '.', exist_ok=True)
    open(path, 'wb').write(b'PVI2' + struct.pack('<I', len(head)) + head + wa + wb); print('wrote', path, os.path.getsize(path), 'bytes')

def load_tags(fb, dims):
    """A row a unit: which sentence, its label (0 no name, then first and further word of shop, thing, person, place)."""
    raw = np.fromfile(fb, dtype=np.int32); i = 0; at = []; lab = []; idx = []
    while i < len(raw):
        n = raw[i + 2]; at.append(raw[i]); lab.append(raw[i + 1]); idx.append(np.unique(raw[i + 3:i + 3 + n] & (dims - 1))); i += 3 + n
    return np.array(at), csr(idx, dims), np.array(lab)

def weights(rows, y, real, power):
    """Each phrase line counts for the root of how many ways it can be said, each sense about the same; hand-written sentences count real times a line."""
    src = [r['src'] for r in rows]; n = collections.Counter(src)
    w = np.array([1 / np.sqrt(n[s]) for s in src]); hand = np.array(['set' in r for r in rows])
    if hand.any(): w[hand] = np.array([1 / n[s] for s, h in zip(src, hand) if h]) * real
    w[[bool(r.get('unsure')) for r in rows]] *= .4
    cs = np.bincount(y[:, 0], w, len(SENSES)); w = w / np.maximum(cs, 1e-9)[y[:, 0]] ** power; return (w / w.mean()).astype(np.float32)
if __name__ == '__main__':
    p = argparse.ArgumentParser(); p.add_argument('js'); p.add_argument('fb'); p.add_argument('--out'); p.add_argument('--without', default=''); p.add_argument('--score', action='store_true')
    p.add_argument('--dims', type=int, default=32768); p.add_argument('--hidden', type=int, default=64); p.add_argument('--epochs', type=int, default=4)
    p.add_argument('--seed', type=int, default=1); p.add_argument('--temp', type=float, default=1.0); p.add_argument('--drop', type=float, default=.45); p.add_argument('--hdrop', type=float, default=.3)
    p.add_argument('--real', type=float, default=30); p.add_argument('--power', type=float, default=.3); p.add_argument('--lr', type=float, default=4e-3); p.add_argument('--l2', type=float, default=2e-6)
    p.add_argument('--tag_dims', type=int, default=32768); p.add_argument('--tag_hidden', type=int, default=32); p.add_argument('--tag_epochs', type=int, default=2); p.add_argument('--tag_real', type=float, default=6); p.add_argument('--tag_drop', type=float, default=.2)
    p.add_argument('--no_tags', action='store_true'); p.add_argument('--no_net', action='store_true'); p.add_argument('--cat_w', type=float, default=.5)
    a = p.parse_args(); rows, X = load(a.js, a.fb, a.dims); y = targets(rows)
    st = np.array([r.get('set', '') for r in rows]); keep = st != a.without if a.without else np.ones(len(rows), bool); K = np.flatnonzero(keep)
    test = np.flatnonzero((st == a.without) & np.array([bool(r.get('first')) for r in rows])) if a.without else []
    m = tm = None
    if not a.no_net:
        w = weights([rows[i] for i in K], y[K], a.real, a.power); soft = np.zeros((len(K), len(SENSES)), np.float32)
        for i, k in enumerate(K):
            for s in rows[k].get('soft', ()): soft[i, SENSES.index(KEY.get(s, s))] = 1
        m = train(X[K], y[K], w, a.hidden, a.epochs, a.seed, [len(SENSES), len(TOPICS), len(CATS), 2], a.drop, a.hdrop, soft=soft, hw=[1, 1, a.cat_w, .3], lr=a.lr, l2=a.l2)
        if a.score and len(test):
            P = predict(m, X[test]); out = [a.without]
            for j, n in enumerate(['sense', 'topic', 'cat', 'many']):
                q = y[test, j] >= 0; ok = P[j][q].argmax(1) == y[test, j][q]; out.append('%s %.3f' % (n, ok.mean()))
            c = P[0].max(1); ok = P[0].argmax(1) == y[test, 0]; out.append('sure %.3f right %.3f' % ((c >= .5).mean(), ok[c >= .5].mean())); print(' '.join(out), flush=True)
    if not a.no_tags:
        ta, TX, ty = load_tags(a.fb + '.tags', a.tag_dims); hand = st[ta] != ''; q = np.flatnonzero(keep[ta])
        tw = np.where(hand, a.tag_real, 1.).astype(np.float32); tw /= tw[q].mean()
        tm = train(TX[q], ty[q][:, None], tw[q], a.tag_hidden, a.tag_epochs, a.seed, [9], a.tag_drop, .1, .02, bs=512)
        if a.score and len(test):
            t = np.flatnonzero(np.isin(ta, test)); pr = predict(tm, TX[t])[0].argmax(1); g = ty[t]; s, u = np.isin(pr, [1, 2]), np.isin(g, [1, 2])
            print(a.without, 'units right %.4f, shop words found %.3f, shop words true %.3f' % ((pr == g).mean(), (s & u).sum() / u.sum(), (s & u).sum() / max(1, s.sum())), flush=True)
    if a.out: save(m, tm, open(a.fb + '.words', encoding='utf-8').read(), a.out, a.temp)
