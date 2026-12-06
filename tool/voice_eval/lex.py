import espeakng_loader,re,csv,sys
from phonemizer.backend.espeak.wrapper import EspeakWrapper
EspeakWrapper.set_library(espeakng_loader.get_library_path()); EspeakWrapper.set_data_path(espeakng_loader.get_data_path())
from phonemizer import phonemize
sys.path.insert(0,'/tmp/asrwork')
D='/tmp/tts/kokoro-multi-lang-v1_0'
known=set(l.split(' ',1)[0] for l in open(f'{D}/lexicon-us-en.txt',encoding='utf8'))
toks=set(l.split(' ')[0] for l in open(f'{D}/tokens.txt',encoding='utf8') if l.strip())
exec(open('/tmp/asrwork/norm.py').read())
words=set()
for r in csv.DictReader(open('/tmp/asrwork/sentences.tsv'),delimiter='\t'):
    for w_ in re.findall(r"[A-Za-z']+",norm(r['text'])): 
        if w_.lower() not in known: words.add(w_.lower())
words=sorted(words); ph=phonemize(words,language='en-us',backend='espeak',with_stress=True)
with open('/tmp/asrwork/extra-lex.txt','w',encoding='utf8') as f:
    for w_,p in zip(words,ph):
        cs=[c for c in p.strip().replace(' ','') if c in toks]
        f.write(w_+' '+' '.join(cs)+'\n')
print(len(words),words)
