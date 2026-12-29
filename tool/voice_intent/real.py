# -*- coding: utf-8 -*-
"""Hand-written sentences with their meaning (real/*.jsonl, all invented) as
training rows: finds the labelled names in the words, then says each sentence
again with other shops, things, people, openings and slips.
usage: real.py TRAIN.jsonl [copies] [seed]   (adds to what gen.py wrote)"""
import json, os, random, re, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import gen as G, names as N, lexicon as L
from more_words import LOCS
SETS = ['dev', 'own', 'own2', 'h1', 'sealed_a', 'h2', 'sealed_b', 'h3', 'sealed_c', 'sealed_d', 'sealed_e', 'sealed_f']
SENSE = dict(log_expense='expense', log_income='income', transfer='transfer', pay_card_bill='bill', split_last='split', correct_last='correct', delete_last='delete', ask='ask', open='open', app_change='change', cancel='cancel', none='none')
plain = lambda w: re.sub(r"['’.\-ـ़ًٌٍَُِّْ]", '', w.lower()).replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا').replace('ى', 'ي').replace('ة', 'ه')
def toks(t): return [(m.start(), m.end(), plain(m[0])) for m in re.finditer(r"[\w'’\-\u0900-\u097f\u0600-\u06ff&.]*[\w\u0900-\u097f\u0600-\u06ff]", t)]
SHOP = {}
for n, c, al in G.SHOPS: SHOP[plain(n).replace(' ', '')] = [n] + al
PER = {}
for d in G.PN.values():
    for k, v in d.items(): PER.setdefault(k, [k]).append(v)
PER['KP'] += ['k p', 'kp', 'kaypee', 'kay pee']
def find(tk, name, free):
    """The words that say name, as (first, end)."""
    want = [plain(x) for x in name.split() if plain(x)]
    j = ''.join(want).replace(' ', '')
    if not j: return None
    for i in range(len(tk)):
        s = ''
        for e in range(i, min(len(tk), i + 6)):
            s += tk[e][2]
            if not all(free[i:e + 1]): break
            if s == j or s == j + 's' or s in ('ب' + j, 'ل' + j, 'و' + j, 'ال' + j, 'بال' + j, 'لل' + j): return i, e + 1
            if len(s) > len(j) + 3: break
    return None
THINGS = {}
for b in G.THING:
    for c, ws in G.THING[b].items():
        for w in ws: THINGS[plain(w)] = c
PLACES = {plain(x) for v in LOCS.values() for x in v.split('|')}
def align(r):
    """Text, spans [start, end, kind] and whether every labelled shop was found."""
    t = r['text']; tk = toks(t); free = [True] * len(tk); sp = []; ok = True; s = r['slots']
    es = s.get('entries') or [s.get('changes') or s]
    def put(names, kind):
        nonlocal ok
        hit = False
        for x in names:
            q = find(tk, x, free)
            while q:
                hit = True; sp.append([tk[q[0]][0], tk[q[1] - 1][1], kind])
                for k in range(*q): free[k] = False
                q = find(tk, x, free) if kind == 'P' else None
            if hit: break
        return hit
    for e in es:
        m = e.get('merchant') or (s.get('name') if s.get('what') == 'rule' else None)
        if m and not put([m] + SHOP.get(plain(m).replace(' ', ''), []) + ([' '.join(m.split()[:-1])] if len(m.split()) > 1 else []), 'S'): ok = False
    ps = list(s.get('people') or []) + [s.get('person')] + [e.get('paid_by') for e in es]
    for e in es: ps += list(e.get('people') or []) + list(e.get('shares') or {})
    for p in dict.fromkeys(p for p in ps if p):
        if re.match(r'(my|mere|mera|meri|मेर|the) ?', p): continue
        put(PER.get(p, [p]), 'P')
    for p, al in PER.items(): put(al, 'P')
    for i in range(len(tk)):
        for e in range(min(len(tk), i + 3), i, -1):
            w = ' '.join(x[2] for x in tk[i:e])
            k = 'T' if w in THINGS else 'L' if w in PLACES else None
            if k and all(free[i:e]):
                sp.append([tk[i][0], tk[e - 1][1], k]); free[i:e] = [False] * (e - i); break
    return t, sorted(sp), ok
def sense(r):
    if r['intent'] == 'settle': return 'settle_in' if r['slots'].get('direction') == 'in' else 'settle_out'
    return SENSE[r['intent']]
def marked(t, sp):
    for a, b, k in reversed(sp): t = t[:a] + G.MK[k] + t[a:b] + G.END + t[b:]
    return t
def again(t, sp, cat, lang, keep, r):
    """The sentence with other names in it. keep: the category must stay."""
    out = t
    for a, b, k in reversed(sp):
        x = t[a:b]; sc = G.script(x)
        if r.random() < .75:
            if k == 'S':
                y, c = G.shop({'en': 'en', 'hi': 'hi', 'ar': 'ar'}[sc], r)
                if keep and not any(z[2] == 'T' for z in sp):
                    for _ in range(12):
                        if c == cat: break
                        y, c = G.shop(sc, r)
                    if c != cat: y = x
                x = y
            elif k == 'T':
                c = THINGS.get(plain(x)); o = G.THING[sc].get(c)
                if o: x = r.choice(o)
            elif k == 'P':
                p = r.choice(G.PEOPLE[:8]) if r.random() < .7 else r.choice(G.PEOPLE); y = G.PN.get(sc, {}).get(p, p if sc == 'en' else None)
                x = y or N.person(sc, r)
            elif k == 'L': x = r.choice(LOCS[sc].split('|'))
        out = out[:a] + G.MK[k] + x + G.END + out[b:]
    return out
CODE = dict(E='expense', E2='expense', I='income', SI='settle_in', SO='settle_out', T='transfer', B='bill', SP='split', C='correct', D='delete', A='ask', O='open', CH='change', X='cancel', N='none', V='none')
def more():
    """real/more.txt: CODE[:category or topic] text ; [shop] {thing} <person>."""
    lang = 'en'
    for i, l in enumerate(open(os.path.join(HERE, 'real', 'more.txt'), encoding='utf-8')):
        l = l.strip()
        if not l or l[0] == '#': continue
        if l[0] == '@': lang = l[1:]; continue
        c, t = l.split(' ', 1); c, _, x = c.partition(':'); a = CODE[c]; x = '' if x == '-' else x
        for o, z, k in ('[]S', '{}T', '<>P'): t = t.replace(o, G.MK[k]).replace(z, G.END)
        q, sp = G.spans(t)
        yield dict(lang=lang, cat=x if a == 'expense' else '', intent=a, topic=x if a == 'ask' else '', src=f'real:more:{i}', set='more', tags=True, soft=[], unsure=False, many=int(c == 'E2') if a == 'expense' else -1), q, sp
def main():
    path = sys.argv[1]; copies = int(sys.argv[2]) if len(sys.argv) > 2 else 30; r = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 1)
    lines = open(path, encoding='utf-8').read().split('\n'); head = json.loads(lines[0]); body = [l for l in lines[1:] if l]
    w = json.load(open(os.path.join(HERE, 'real', 'world.json'), encoding='utf-8')); wi = len(head['worlds']); head['worlds'].append(dict(people=w['people'], goals=w['goals'], cards=w['cards'], accounts=w['accounts']))
    lost = n = 0
    heard = {f[:-5]: json.load(open(os.path.join(HERE, 'real', 'heard', f), encoding='utf-8')) for f in sorted(os.listdir(os.path.join(HERE, 'real', 'heard')))}
    def say(base, t, sp, copies=copies):
        nonlocal n
        seen = set()
        for c in range(copies + 1):
            if c == 0: q, z = t, sp
            else:
                m = again(t, sp, base['cat'], base['lang'], bool(base['cat']), r) if c % 4 else marked(t, sp)
                if r.random() < .5: m = G.around(m, base['lang'], base['intent'], r)
                if r.random() < .15: m = m.lower().replace(',', '')
                q, z = G.spans(re.sub(r'\s+', ' ', G.bend(m, base['lang'], r)).strip())
            if q in seen or not q: continue
            seen.add(q); n += 1
            body.append(json.dumps(dict(base, text=q, spans=z, first=c == 0), ensure_ascii=False))
    for st in SETS:
        for l in open(os.path.join(HERE, 'real', st + '.jsonl'), encoding='utf-8'):
            if not l.strip(): continue
            x = json.loads(l); t, sp, ok = align(x); lost += not ok; a = sense(x); s = x['slots']
            if not ok and '-v' in sys.argv: print(st, x['text'], s)
            es = s.get('entries') or []; cats = {e.get('category') for e in es}; cat = next(iter(cats)) if len(cats) == 1 else ''
            others = {sense(o) for o in x.get('also_ok') or [] if 'intent' in o} - {a}
            base = dict(w=wi, lang=x['lang'], cat=(cat or '') if a == 'expense' else '', intent=a, topic=(s.get('topic') or 'other') if a == 'ask' else '', src=f'real:{st}:{x["id"]}', set=st, tags=ok, soft=sorted(others), unsure=x.get('clarify') == 'intent', many=int(len(es) > 1) if a == 'expense' else -1)
            say(base, t, sp)
            # What recognisers made of the same sentence read aloud.
            for t in filter(str.strip, heard.get(st, {}).get(x['id'], [])):
                t, sp, ok = align(dict(x, text=t)); say(dict(base, tags=ok, src=f'real:{st}_heard:{x["id"]}'), t, sp, copies // 3)
    for base, t, sp in more(): say(dict(base, w=r.randrange(wi + 1) if r.random() < .3 else wi), t, sp)
    with open(path, 'w', encoding='utf-8') as f: f.write(json.dumps(head, ensure_ascii=False) + '\n' + '\n'.join(body) + '\n')
    print(n, 'hand-written rows,', lost, 'with a shop not found in the words')
if __name__ == '__main__': main()
