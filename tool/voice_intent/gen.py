# -*- coding: utf-8 -*-
"""Made-up sentences for the voice intent net. Seeded: same output every run.
usage: gen.py OUT.jsonl [per_line] [seed]"""
import json, os, random, re, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import lexicon as L
from hi_words import HI
import names as N
from more_words import LOCS

# ---------- phrase grammar: (a|b|) groups, {slot}, {slot?} ----------
def parse(s):
    i = 0
    def seq(end):
        nonlocal i
        alts, cur, buf = [], [], ''
        while i < len(s):
            c = s[i]
            if c == '(':
                if buf: cur.append(buf); buf = ''
                i += 1; cur.append(seq(')'))
            elif c == ')' and end == ')':
                i += 1
                if buf: cur.append(buf)
                alts.append(cur); return alts
            elif c == '|' and end == ')':
                if buf: cur.append(buf); buf = ''
                alts.append(cur); cur = []; i += 1
            else: buf += c; i += 1
        if buf: cur.append(buf)
        alts.append(cur); return alts
    return seq('')[0]
def render(t, r):
    out = []
    for x in t: out.append(x if isinstance(x, str) else render(r.choice(x), r))
    return ''.join(out)
def load():
    rows = []
    for f, lang in (('en', 'en'), ('hinglish', 'hinglish'), ('ar', 'ar'), ('other', 'other'), ('en2', 'en'), ('hinglish2', 'hinglish'), ('ar2', 'ar'), ('other2', 'other'), ('en3', 'en'), ('hinglish3', 'hinglish'), ('ar3', 'ar'), ('other3', 'other')):
        lab = None
        for ln in open(os.path.join(HERE, 'phrases', f + '.txt'), encoding='utf-8'):
            ln = ln.strip()
            if not ln: continue
            if ln[0] == '#': lab = ln[1:].strip(); continue
            t = parse(ln); rows.append((lang, lab, t, f + ':' + ln[:60]))
            if lang == 'hinglish': rows.append(('hi', lab, t, f + ':' + ln[:60]))
    return rows

# ---------- numbers in words ----------
E1 = 'zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen'.split()
E10 = '. . twenty thirty forty fifty sixty seventy eighty ninety'.split()
def en(n, r):
    if n < 20: return E1[n]
    if n < 100: return E10[n // 10] + ('' if n % 10 == 0 else ' ' + E1[n % 10])
    if n < 1000:
        if 110 <= n and n % 100 >= 10 and r.random() < .35: return E1[n // 100] + ' ' + en(n % 100, r)
        return (('a' if n // 100 == 1 and r.random() < .4 else E1[n // 100]) + ' hundred' + ('' if n % 100 == 0 else r.choice([' ', ' and ']) + en(n % 100, r)))
    if n < 100000: return en(n // 1000, r) + r.choice([' thousand', ' thousand', ' thousand', ' k'] if n % 1000 == 0 else [' thousand']) + ('' if n % 1000 == 0 else ' ' + en(n % 1000, r))
    return en(n // 100000, r) + ' lakh' + ('' if n % 100000 == 0 else ' ' + en(n % 100000, r))
HL = [x.split(';') for x in L.HI_LIST]
def hi(n, r, deva):
    def u(k): return r.choice(HL[k - 1][1].split(',')) if deva else r.choice(HL[k - 1][0].split(',')[:2])
    w = (lambda a, b: b if deva else a)
    if n < 100: return u(n)
    if r.random() < .5:
        if n == 150: return w('dedh sau', 'डेढ़ सौ')
        if n == 250: return w('dhai sau', 'ढाई सौ')
        if n == 1500: return w('dedh hazaar', 'डेढ़ हजार')
        if n == 2500: return w('dhai hazaar', 'ढाई हजार')
        if n > 300 and n < 1000 and n % 100 == 50: return w('sadhe ', 'साढ़े ') + u(n // 100) + w(' sau', ' सौ')
        if n > 3000 and n < 99000 and n % 1000 == 500: return w('sadhe ', 'साढ़े ') + u(n // 1000) + w(' hazaar', ' हजार')
    if n < 1000: return ('' if n < 200 and r.random() < .4 else u(n // 100) + ' ') + w('sau', 'सौ') + ('' if n % 100 == 0 else ' ' + u(n % 100))
    if n < 100000: return u(n // 1000) + ' ' + w(r.choice(['hazaar', 'hazar', 'hajar']), r.choice(['हजार', 'हज़ार'])) + ('' if n % 1000 == 0 else ' ' + hi(n % 1000, r, deva))
    return u(min(99, n // 100000)) + w(' lakh', ' लाख') + ('' if n % 100000 == 0 else ' ' + hi(n % 100000, r, deva))
A1 = '. واحد اثنين ثلاثة أربعة خمسة ستة سبعة ثمانية تسعة عشرة'.split()
AT = {11: 'احدعش', 12: 'اثنعش', 13: 'ثلاثطعش', 14: 'اربعطعش', 15: 'خمسطعش', 16: 'ستطعش', 17: 'سبعطعش', 18: 'ثمنطعش', 19: 'تسعطعش'}
A10 = '. . عشرين ثلاثين أربعين خمسين ستين سبعين ثمانين تسعين'.split()
AH = '. مية ميتين ثلاثمية أربعمية خمسمية ستمية سبعمية ثمانمية تسعمية'.split()
def ar(n, r):
    if n <= 10: return A1[n]
    if n < 20: return AT[n]
    if n < 100: return (A1[n % 10] + ' و' if n % 10 else '') + A10[n // 10]
    if n < 1000: return AH[n // 100] + ('' if n % 100 == 0 else ' و' + ar(n % 100, r))
    k = n // 1000
    h = 'ألف' if k == 1 else 'ألفين' if k == 2 else ar(k, r) + (' آلاف' if k <= 10 else ' ألف')
    return h + ('' if n % 1000 == 0 else ' و' + ar(n % 1000, r))
def value(r, big=False):
    x = r.random()
    if big or x < .12: return r.choice([1000, 1200, 1500, 2000, 2500, 3000, 3500, 4500, 5000, 7500, 8000, 10000, 12000, 15000, 25000, 50000, 100000, r.randint(1000, 30000)])
    if x < .45: return r.choice([10, 15, 20, 25, 30, 35, 40, 45, 50, 60, 70, 75, 80, 90, 100, 110, 120, 150, 180, 200, 250, 300, 350, 400, 500, 600, 750, 800, 900])
    if x < .85: return r.randint(5, 400)
    return r.randint(100, 999)
CURS = {'en': {'AED': ['dirhams', 'dirhams', 'aed', 'dirham', 'dhs', 'bucks'], 'INR': ['rupees', 'rs', 'inr'], 'USD': ['dollars', 'usd'], 'EUR': ['euros'], 'GBP': ['pounds'], 'SAR': ['riyals']},
 'hinglish': {'AED': ['dirham', 'dirham', 'aed', 'dhs'], 'INR': ['rupaye', 'rupaye', 'rupay', 'rupees', 'rs'], 'USD': ['dollar']},
 'hi': {'AED': ['दिरहम'], 'INR': ['रुपये', 'रुपए', 'रुपये', 'रूपए'], 'USD': ['डॉलर']},
 'ar': {'AED': ['درهم', 'درهم', 'دراهم'], 'INR': ['روبية'], 'USD': ['دولار'], 'SAR': ['ريال']}}
CURS['other'] = CURS['en']
def num(v, lang, r):
    if r.random() < .5:
        if v < 400 and lang in ('en', 'other') and r.random() < .1: return '%d.%02d' % (v, r.choice([50, 25, 75, 99, 95]))
        s = str(v)
        if v >= 1000 and r.random() < .4: s = f'{v:,}'
        if lang == 'ar' and r.random() < .5: s = s.translate(str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩'))
        return s
    if lang in ('en', 'other'): return en(v, r)
    if lang == 'ar': return ar(v, r)
    if lang == 'hinglish' and r.random() < .3: return en(v, r)
    return hi(v, r, lang == 'hi')
def amt(lang, r, big=False):
    s = num(value(r, big), lang, r); x = r.random()
    if x < .38: return s
    home = .75 if lang in ('en', 'ar', 'other') else .5
    c = CURS[lang]; k = 'AED' if r.random() < home else r.choice([q for q in c if q != 'AED'])
    w = r.choice(c[k])
    if lang == 'en' and k == 'AED' and r.random() < .08: w = r.choice(L.CUR_AFTER_NUM)
    if lang in ('en', 'other') and w in ('aed', 'dhs', 'rs', 'usd') and r.random() < .4: return w + ' ' + s
    return s + ' ' + w

# ---------- names ----------
SHOPS = [(p[0], p[1], p[2].split(',')) for p in (l.split('|') for l in L.SHOPS_RAW.strip().splitlines())]
script = lambda w: 'hi' if any('\u0900' <= c <= '\u097f' for c in w) else 'ar' if any('\u0600' <= c <= '\u06ff' for c in w) else 'en'
def by_script(ws):
    o = {'en': [], 'hi': [], 'ar': []}
    for w in ws: o[script(w)].append(w)
    return o
SHOPS_BY = {k: [a for n, c, al in SHOPS for a in al if script(a) == k and len(a) > 2] for k in ('en', 'hi', 'ar')}
UNK = {'en': "gupta store|zafran|madina restaurant|al noor cafeteria|the hot pan|blue ginger|mama leila|royal tailors|city mart|green valley|the corner shop|bake house|nalli|sangeetha|kamat|puranmal|bu qtair|al reef bakery|calicut paragon|bombay bungalow|wafi gourmet|home bakery|brew lab|golden dragon|sunrise supermarket|al fanar|arabian tea house|the maine|pickl|high joint|kinza|reif|orfali|chillis|mango tree|fresh basket|quick wash|smart fix|dr batra|kaya clinic|gold souk|dragon mart|city centre|ibn battuta|the noodle house|bikaner sweets|sharma ji|krishna stores|raju tea stall|big bazaar|spencers|more supermarket|chroma|book world|kinokuniya|magrudys|borders|toys r us|babyshop|hamleys|red tag|matalan|the entertainer|fun city|kidzania|laser drome|topgolf|hatta|desert safari".split('|'),
 'hi': "गुप्ता स्टोर|शर्मा जी|राजू टी स्टॉल|कृष्णा स्टोर|ज़ाफरान|मदीना रेस्टोरेंट|सिटी मार्ट|नल्ली|संगीता|बीकानेर स्वीट्स|बिग बाज़ार|गोल्ड सूक|ड्रैगन मार्ट|फ्रेश बास्केट|काया क्लिनिक|किंग्स".split('|'),
 'ar': "مطعم الفنار|مخبز الريف|بو قطير|زعفران|مطعم المدينة|بقالة النور|محل الورد|كافيه لافندر|سوق الذهب|دراغون مارت|صالون الجمال|مطعم البيت|حلويات الشام|المطبخ الهندي|مكتبة دبي|خياط الملك".split('|')}
THING = {k: {} for k in ('en', 'hi', 'ar')}
for _l in L.THINGS_RAW.strip().splitlines():
    _c, _al = _l.split('|')
    for _k, _v in by_script(_al.split(',')).items(): THING[_k].setdefault(_c, []).extend(_v)
XTHING = {'en': 'a birthday cake|dog food|a new kettle|curtains|a football|printer ink|dinner with the team|the kids|a parking fine|a visa stamp|passport renewal|stamps|a sim card|batteries|baby formula|diapers|office supplies|a bike repair|tyres|a new tyre|vacuum cleaner|a rug|gardening stuff|swimming class|piano lessons|a donation|the plumber|water bottles|a painting|contact lenses|glasses|a phone|an iphone|a laptop|a tv|a playstation|a holiday|a new sofa|the wedding|gold chain|keyboard'.split('|'),
 'hi': 'केक|जूता|खिलौने|टायर|पर्दे|चश्मा|डायपर|फोन|आईफोन|लैपटॉप|टीवी|सोने की चेन|घड़ी|दवाइयां|पानी की बोतल'.split('|'),
 'ar': 'كيكة|العاب للاطفال|تاير|ستاير|نظارة|حفاضات|تلفون|ايفون|لابتوب|تلفزيون|سلسلة ذهب|ساعة|غسالة|كتب المدرسة|ماي|سجادة'.split('|')}
CAT = {'en': [a for a in L.CATEGORY_NAMES if script(a) == 'en'] + ['fuel', 'petrol', 'eating out', 'telecom', 'coffee', 'rent', 'clothes', 'gifts', 'taxis', 'medicines', 'bills', 'everything'],
 'hi': 'ग्रॉसरी|राशन|खाने|शॉपिंग|पेट्रोल|दवाई|बिजली|कपड़े|ट्रांसपोर्ट|एंटरटेनमेंट|ट्रैवल|बाहर खाना|पढ़ाई|किराया'.split('|'),
 'ar': 'البقالة|المطاعم|الأكل|المواصلات|التسوق|الترفيه|الفواتير|الصحة|السفر|البترول|القهوة|التعليم|الكهرباء|الملابس'.split('|')}
CAT['hinglish'] = CAT['en'][:12] + 'rashan|khane|petrol|kapde|dawai|bijli|bahar khana|kiraya|ghumne|sabzi'.split('|'); CAT['other'] = CAT['en']
PEOPLE = 'KP Ali Sara Rahul Omar Priya Fatima Deepak Arjun Neha Vikram Aisha Hassan Khalid Mariam Noura John Maria Sanjay Anita Ravi Imran Zoya Ahmed Layla Yousef Kiran Pooja Rohan Meera Tom Lisa Joel Abdullah Hessa Salim JD Ankit Nikhil Divya'.split()
PN = {'hi': dict(KP='केपी', Ali='अली', Sara='सारा', Rahul='राहुल', Omar='उमर', Priya='प्रिया', Fatima='फातिमा', Deepak='दीपक', Arjun='अर्जुन', Neha='नेहा', Vikram='विक्रम', Aisha='आयशा', Sanjay='संजय', Anita='अनीता', Kiran='किरण', Pooja='पूजा', Rohan='रोहन', Meera='मीरा', Imran='इमरान', Ankit='अंकित', Nikhil='निखिल', Divya='दिव्या'),
 'ar': dict(KP='كي بي', Ali='علي', Sara='سارة', Rahul='راهول', Omar='عمر', Priya='بريا', Fatima='فاطمة', Deepak='ديباك', Aisha='عائشة', Hassan='حسن', Khalid='خالد', Mariam='مريم', Noura='نورة', Ahmed='أحمد', Layla='ليلى', Yousef='يوسف', Abdullah='عبدالله', Hessa='حصة', Salim='سالم', Imran='عمران')}
REL = {'en': 'my brother|my sister|my roommate|my flatmate|my friend|my wife|my colleague|my cousin|him|her|them|the guys'.split('|'), 'hinglish': 'mere bhai|dost|roommate|behen|bhaiya|cousin|usse|unke'.split('|'), 'hi': 'मेरे भाई|दोस्त|रूममेट|बहन|उस'.split('|'), 'ar': 'اخوي|صديقي|رفيجي|اختي|زميلي'.split('|')}
REL['other'] = REL['en']
SRC = {'en': 'salary|salary|bonus|refund|cashback|commission|dividend|interest|freelance money|paycheck|rent|pocket money|stipend|incentive|allowance|tax refund|reimbursement'.split('|')}
SRC['other'] = SRC['en']
DAY = {'en': 'yesterday|last night|today|this morning|this evening|two days ago|3 days ago|a week ago|on monday|last friday|on tuesday|on the 3rd|on 12 december|the day before yesterday|just now|last week|earlier today'.split('|'),
 'hinglish': 'kal|aaj|parso|kal raat|aaj subah|do din pehle|monday ko|shukravaar ko|pichle hafte|abhi|teen din pehle|yesterday|sunday ko|kal shaam'.split('|'),
 'hi': 'कल|आज|परसों|कल रात|आज सुबह|दो दिन पहले|सोमवार को|शुक्रवार को|पिछले हफ्ते|अभी|तीन दिन पहले|रविवार को|कल शाम'.split('|'),
 'ar': 'أمس|اليوم|أول أمس|البارحة|قبل يومين|يوم الجمعة|يوم الاثنين|الصبح|الليلة|قبل اسبوع|الحين|قبل ثلاثة أيام|امبارح'.split('|')}
DAY['other'] = DAY['en'] + ['kahapon', 'kanina', 'innale']
PER = {k: [w for w, v in L.PERIODS.items() if (script(w) == k)] for k in ('en', 'hi', 'ar')}
HING_P = re.compile(r'mahine|hafte|saal|aaj|kal|iss?\b|pichh?le')
PER['hinglish'] = [w for w in PER['en'] if HING_P.search(w)] + ['this month', 'last month', 'this week', 'november mein', 'last week', 'december mein', 'pichle saal']
PER['en'] = [w for w in PER['en'] if not HING_P.search(w) and 'next' not in w] + ['in november', 'in october', 'since monday', 'so far', 'over the weekend', 'this year so far', 'in the last {n} days', 'between monday and friday', 'in december', 'in may']
PER['hi'] += ['नवंबर में', 'दिसंबर में', 'अब तक']; PER['ar'] += ['في نوفمبر', 'شهر نوفمبر', 'لين الحين', 'في ديسمبر', 'هالشهر', 'هالشهر', 'الشهر اللي طاف']
PER['ar'] = [p for p in PER['ar'] if p != 'الشهر']; PER['other'] = PER['en']
SCR = {k: sorted({a for n, al in L.SCREENS.items() for a in al if script(a) == k and a not in ('ai', 'sync', 'plus', 'pro', 'split', 'budget', 'home', 'the vault')}) for k in ('en', 'hi', 'ar')}
SCR['hinglish'] = SCR['en'] + ['kharche', 'cards', 'budget', 'settings', 'reports', 'splits']; SCR['other'] = SCR['en']; SCR['en'] += ['budget', 'splits', 'cards', 'settings', 'home']
WD = {'en': 'monday tuesday wednesday thursday friday saturday sunday'.split(), 'hinglish': 'monday friday sunday somvaar shukravaar shanivaar ravivaar mangalvaar'.split(), 'hi': 'सोमवार मंगलवार बुधवार गुरुवार शुक्रवार शनिवार रविवार'.split(), 'ar': 'الاثنين الثلاثاء الأربعاء الخميس الجمعة السبت الأحد'.split()}
WD['other'] = WD['en']
MON = 'january february march april may june july august september october november december'.split()
GOALS = ['Japan trip', 'Emergency fund', 'New car', 'Wedding', 'House down payment', 'Laptop', 'Hajj', 'Masters degree', 'Europe holiday', 'Bike']
GN = {'hi': ['जापान ट्रिप', 'इमरजेंसी फंड', 'नई कार', 'शादी', 'घर', 'लैपटॉप', 'हज', 'यूरोप ट्रिप', 'बाइक'], 'ar': ['رحلة اليابان', 'صندوق الطوارئ', 'السيارة الجديدة', 'العرس', 'البيت', 'اللابتوب', 'الحج', 'السفر', 'الدراسة']}
CATNEW = {'en': 'pets|kids|gaming|side hustle|baby|car stuff|temple|sports|hobbies|office lunch|work trips|eid|beauty'.split('|'), 'hi': 'पालतू|बच्चे|गेमिंग|मंदिर|खेल|ऑफिस लंच'.split('|'), 'ar': 'الحيوانات|الاطفال|الالعاب|الهدايا|الرياضة|العيد'.split('|')}
BANKS = [('Mashreq', 'Cashback'), ('ADCB', '365'), ('Emirates NBD', 'noon One'), ('HDFC', 'Regalia'), ('FAB', 'Platinum'), ('ICICI', 'Amazon'), ('Emirates NBD', 'Skywards'), ('ADIB', 'Gold'), ('SBI', 'Titanium'), ('Citi', 'Rewards'), ('HSBC', 'Infinite'), ('Axis', 'Traveller')]
ACCS = [('adcb_current', 'ADCB Current', 'AED'), ('enbd_savings', 'ENBD Savings', 'AED'), ('wio', 'Wio', 'AED'), ('hdfc_nre', 'HDFC NRE', 'INR'), ('sbi_savings', 'SBI Savings', 'INR'), ('cash', 'Cash', 'AED'), ('fab_current', 'FAB Current', 'AED'), ('mashreq_neo', 'Mashreq Neo', 'AED'), ('liv', 'Liv', 'AED'), ('icici_nro', 'ICICI NRO', 'INR'), ('kotak', 'Kotak Savings', 'INR')]
def worlds():
    r = random.Random(5); out = []
    for i in range(24):
        ps = PEOPLE[:8] if i % 3 == 0 else r.sample(PEOPLE, 8)
        cs = BANKS[:4] if i % 3 == 0 else r.sample(BANKS, r.choice([2, 3, 4, 5]))
        ac = ACCS[:6] if i % 3 == 0 else r.sample(ACCS, r.choice([3, 4, 5, 6]))
        out.append(dict(people=ps, goals=GOALS[:2] if i % 3 == 0 else r.sample(GOALS, 2),
            cards=[dict(id=f'c{j}', issuer=b, name=n, last4=str(1000 + (i * 37 + j * 1111) % 9000)) for j, (b, n) in enumerate(cs)],
            accounts=[dict(id=a, name=n, currency=c) for a, n, c in ac]))
    return out
def pick(d, lang, r): return r.choice(d.get(lang) or d['en'])
def base(lang): return {'hinglish': 'en', 'other': 'en'}.get(lang, lang)
def bank(b, lang, r): return r.choice([x for x in L.BANKS[b] if script(x) == lang] or [x for x in L.BANKS[b] if script(x) == 'en'])
def card(w, lang, r):
    c = r.choice(w['cards']); b = bank(c['issuer'], base(lang), r)
    p = [x for x in L.CARD_PRODUCTS.get(c['name'].lower(), [c['name'].lower()])]
    p = r.choice([x for x in p if script(x) == base(lang)] or [c['name'].lower()])
    cw = {'en': ['card', 'credit card'], 'hinglish': ['card', 'credit card', 'wala card'], 'hi': ['कार्ड', 'क्रेडिट कार्ड'], 'ar': ['']}.get(lang, ['card'])
    f = r.random()
    s = b if f < .3 else f'{b} {p}' if f < .55 else p if f < .65 else None
    if s is None: s = f'{b} {r.choice(cw)}' if f < .85 or lang == 'ar' else f'{b} {p} {r.choice(cw)}' if f < .95 else f'card ending {c["last4"]}'
    return s.strip()
def acc(w, lang, r, avoid=None):
    a = r.choice([x for x in w['accounts'] if x['name'] != avoid] or w['accounts']); n = a['name']; parts = n.split(' ')
    if n == 'Cash': return r.choice({'hi': ['कैश'], 'ar': ['الكاش']}.get(lang, ['cash'])), n
    b = {'ENBD': 'Emirates NBD', 'Kotak': 'Kotak'}.get(parts[0], parts[0]); s = bank(b, base(lang), r)
    if len(parts) > 1 and r.random() < .55:
        k = parts[1].lower(); al = L.ACC_PRODUCTS.get(k, [k]); s += ' ' + r.choice([x for x in al if script(x) == base(lang)] or [k])
    if r.random() < .2: s += {'hi': ' अकाउंट', 'ar': ''}.get(lang, ' account')
    return s, n
SHOPS_CAT = {a: c for n, c, al in SHOPS for a in al}
MALLS = {'Dubai Mall', 'Mall of the Emirates', 'Nol'}
SHOPS_SAY = {k: [a for n, c, al in SHOPS if n not in MALLS for a in al if script(a) == k and len(a) > 2] for k in ('en', 'hi', 'ar')}
def shop(lang, r):
    b = base(lang); x = r.random()
    if x < .08: return r.choice(UNK[b]), None
    if b != 'en' and r.random() < .12: b = 'en'
    if x < .55: return N.shop(b, r)
    s = r.choice(SHOPS_SAY[b]); return s, SHOPS_CAT[s]
HOW = {'en': ['with cash', 'by card', 'on my card', 'in cash', 'with apple pay', 'for work', 'for the kids', 'for her birthday', 'with the family', 'on tabby'], 'ar': ['كاش', 'بالبطاقة', 'نقد', 'للاولاد', 'مع العائلة', 'بابل باي']}
MK = {'S': '\ue001', 'T': '\ue002', 'P': '\ue003', 'L': '\ue004'}; END = '\ue000'
def fill(s, lang, w, r, info):
    used = {}
    def one(m):
        x = raw(m); k = m[1].rstrip('?').rstrip('2')
        t = {'shop': 'S', 'thing': 'T', 'per': 'P', 'loc': 'L'}.get(k)
        if k == 'per' and x in REL.get(lang, ()): t = None
        return x if not t or not x else MK[t] + x + END
    def raw(m):
        k = m[1]; opt = k.endswith('?'); k = k.rstrip('?')
        if opt and r.random() < (.72 if k == 'how' else .5): return ''
        b = base(lang)
        if k == 'loc':
            x = r.choice(LOCS['en' if lang in ('en', 'other', 'hinglish') else b].split('|'))
            return x[4:] if lang == 'hinglish' and x.startswith('the ') else x
        if k == 'amt': return amt(lang, r)
        if k == 'n': return num(r.randint(2, 60), lang, r)
        if k == 'time': return r.choice(['8', '5 30', 'seven', '9 pm', 'ten oclock', 'half past six', '3', 'noon time'])
        if k in ('shop', 'shop2'):
            x, c = shop(lang, r); info.setdefault('shop', c); return x
        if k in ('thing', 'thing2'):
            if r.random() < .15: return r.choice(XTHING[b])
            t = THING[b]; c = r.choice([c for c in t if t[c]]); info.setdefault('thing', c); return r.choice(t[c])
        if k in ('cat', 'cat2'): return r.choice(CAT.get(lang) or CAT[b])
        if k in ('per', 'per2'):
            if r.random() < .07 and k == 'per': return r.choice(REL[lang])
            if r.random() < .25: return N.person(b, r)
            ps = w['people'] if r.random() < .88 else PEOPLE
            n = r.choice([p for p in ps if p != used.get('per')]); used['per'] = n
            n = PN.get(lang, {}).get(n, n)
            return 'k p' if n == 'KP' and r.random() < .3 else n
        if k == 'card' or k == 'card2': return card(w, lang, r)
        if k == 'acc' or k == 'acc2':
            s, n = acc(w, lang, r, used.get('acc')); used['acc'] = n; return s
        if k == 'day': return pick(DAY, lang, r)
        if k == 'how': return r.choice(HOW.get(lang, HOW['en']))
        if k == 'period': return r.choice(PER[lang]).replace('{n}', str(r.randint(2, 60)))
        if k == 'screen': return r.choice(SCR[lang])
        if k == 'goal': return r.choice(GN[lang]) if lang in GN else r.choice(w['goals']).lower().replace(' trip', r.choice([' trip', '']))
        if k == 'goalnew': return r.choice(GN[lang]) if lang in GN else r.choice(GOALS + ['a new phone', 'my sisters wedding', 'a holiday', 'home', 'umrah', 'macbook']).lower()
        if k in ('catnew', 'catnew2'): return r.choice(CATNEW[b])
        if k == 'wd': return r.choice(WD[lang])
        if k == 'month': return r.choice(MON)
        if k == 'src': return r.choice(SRC['en'])
        raise KeyError(k)
    return re.sub(r'\{([a-z0-9]+\??)\}', one, s)
def deva(t):
    # words of the Hinglish list to Devanagari; slots are filled afterwards
    return re.sub(r'\{[^}]*\}|[a-z]+', lambda m: m[0] if m[0][0] == '{' else HI.get(m[0], m[0]), t).replace('-', ' ')

# ---------- how people and recognisers bend it ----------
FILL = {'en': (['um', 'uh', 'okay', 'so', 'hey', 'yeah', 'well', 'like', 'hey pulse', 'please', 'listen', 'hmm', 'right so', 'ok', 'man'], ['please', 'thanks', 'okay', 'yeah', 'man', 'bro', 'i think', 'thank you', 'you know']),
 'hinglish': (['arre', 'yaar', 'bhai', 'acha', 'haan', 'suno', 'toh', 'matlab', 'okay', 'um', 'pulse'], ['yaar', 'bhai', 'please', 'na', 'theek hai', 'ok', 'ji', 'jaldi']),
 'hi': (['अरे', 'यार', 'भाई', 'अच्छा', 'हां', 'सुनो', 'तो', 'मतलब'], ['यार', 'भाई', 'प्लीज', 'ना', 'ठीक है', 'जी']),
 'ar': (['يعني', 'طيب', 'اه', 'والله', 'اسمع', 'اوكي', 'يا بلس', 'شوف', 'هلا'], ['لو سمحت', 'بليز', 'شكرا', 'والله', 'اوكي', 'يعني'])}
FILL['other'] = FILL['en']
SOUND = [(' for ', ' four '), (' to ', ' two '), (' at ', ' add '), (' at ', ' that '), (' spent ', ' spend '), (' spent ', ' spin '), (' paid ', ' pay '), (' paid ', ' pain '), (' card ', ' car '), (' card ', ' cart '), (' bill ', ' bell '), (' split ', ' spleet '), (' budget ', ' budge it '), (' cash ', ' catch '), (' owe ', ' oh '), (' owes ', ' oz '), (' move ', ' moves '), (' set ', ' said '), (' my ', ' mine '), (' in ', ' an '), (' the ', ' a '), (' a ', ' the '), (' i ', ' '), (' log ', ' lock '), (' log ', ' lug '), (' add ', ' and '), (' undo ', ' and do '), (' salary ', ' celery '), (' goal ', ' gold '), (' due ', ' do '), (' much ', ' match '), (' was ', ' is '), (' not ', ' nut '), (' mein ', ' main '), (' kharch ', ' karch '), (' diye ', ' die '), (' kiye ', ' key '), (' hai ', ' high '), (' ka ', ' car '), (' ke ', ' k '), (' bheje ', ' beige '), (' liya ', ' leah '), (' pe ', ' pay '), (' se ', ' say '), (' ne ', ' nay '), (' kitna ', ' kitne ')]
CLAUSES = {'expense', 'income', 'settle_in', 'settle_out', 'transfer', 'bill'}
def around(s, lang, sense, r):
    if sense not in CLAUSES: return s
    if r.random() < .16: s = r.choice(N.CTX[lang]) + ' ' + s
    if r.random() < .16: s = s + ' ' + r.choice(N.REM[lang])
    return s
def bend(s, lang, r):
    pre, post = FILL[lang]
    if r.random() < .14: s = r.choice(pre) + ' ' + s
    if r.random() < .08: s = s + ' ' + r.choice(post)
    if r.random() < .13 and lang in ('en', 'hinglish', 'other'):
        s = f' {s} '; a, b = r.choice(SOUND); s = s.replace(a, b, 1)
        a, b = r.choice(SOUND); s = s.replace(a, b, 1).strip()
    ws = s.split()
    mark = lambda w: any('\ue000' <= c <= '\ue004' for c in w)
    if len(ws) > 4 and r.random() < .05:
        i = r.randrange(len(ws))
        if not mark(ws[i]): del ws[i]
    if len(ws) > 2 and r.random() < .03: 
        i = r.randrange(len(ws))
        if not mark(ws[i]): ws.insert(i, ws[i])
    if r.random() < .09:
        i = r.randrange(len(ws)); w = ws[i]
        if len(w) > 3 and not w[0].isdigit():
            j = r.randrange(1, len(w)); x = r.random()
            if mark(w[j]): j = 0
            if j: ws[i] = w[:j] + w[j + 1:] if x < .4 else w[:j] + w[j] + w[j:] if x < .6 else w[:j] + r.choice('aeioutdkmnrs' if lang not in ('hi', 'ar') else w) + w[j + 1:]
    return ' '.join(ws)

def spans(s):
    out, sp, at = '', [], None
    for c in s:
        if c == END:
            if at: sp.append([at[0], len(out), at[1]]); at = None
        elif '\ue001' <= c <= '\ue004': at = (len(out), 'STPL'['\ue001\ue002\ue003\ue004'.index(c)])
        else: out += c
    return out, sp
def main():
    out, per, seed = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 60, int(sys.argv[3]) if len(sys.argv) > 3 else 1
    r = random.Random(seed); W = worlds(); rows = load(); n = 0
    seen_in = {}
    body = []
    def emit(i, lang, s, lab, src, seen):
        nonlocal n
        a, _, b = lab.partition('/'); info = {}
        for w in set(re.sub(r'\{[^}]*\}', ' ', s).split()): seen_in.setdefault(w, set()).add(src)
        s = re.sub(r'\s+', ' ', bend(fill(around(s, lang, a, r), lang, W[i], r, info), lang, r)).strip()
        t, sp = spans(s)
        if not t or t in seen: return
        seen.add(t); c = (info.get('thing') or info.get('shop') or '') if a == 'expense' else ''
        body.append(json.dumps({'w': i, 'lang': lang, 'text': t, 'spans': sp, 'cat': c, 'intent': a, 'topic': b, 'src': src}, ensure_ascii=False)); n += 1
    for li, (lang, lab, t, src) in enumerate(rows):
        seen = set()
        for _ in range(per):
            s = render(t, r)
            emit(r.randrange(len(W)), lang, deva(s) if lang == 'hi' else s, lab, src, seen)
    for lang, k in (('en', 220), ('hinglish', 110), ('hi', 110), ('ar', 110), ('other', 45)):
        seen = set()
        for _ in range(k * per):
            s, key = N.compose(lang, r); s = render(parse(s), r)
            emit(r.randrange(len(W)), lang, deva(s) if lang == 'hi' else s, 'expense', lang + ':compose:' + key, seen)
    vocab = {w for w, l in seen_in.items() if len(l) > 1}
    for l in list(N.CTX.values()) + list(N.REM.values()):
        for x in l: vocab |= set(re.sub(r'\{[^}]*\}', ' ', x).split())
    for a, b in FILL.values(): vocab |= set(' '.join(a + b).split())
    with open(out, 'w', encoding='utf-8') as f:
        f.write(json.dumps({'worlds': W, 'vocab': sorted(vocab)}, ensure_ascii=False) + '\n' + '\n'.join(body) + '\n')
    print(n, 'sentences from', len(rows), 'lines', len(vocab), 'words')
if __name__ == '__main__': main()
