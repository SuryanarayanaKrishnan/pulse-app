import sherpa_onnx as so, numpy as np, soundfile as sf, os, csv, sys
import scipy.signal as ss
T='/tmp/tts'
out='/tmp/asrwork/clips'; os.makedirs(out,exist_ok=True)
rows=list(csv.DictReader(open('/tmp/asrwork/sentences.tsv'),delimiter='\t'))
def kok(d,extra={}):
    return so.OfflineTts(so.OfflineTtsConfig(model=so.OfflineTtsModelConfig(kokoro=so.OfflineTtsKokoroModelConfig(
        model=f'{T}/{d}/model.onnx',voices=f'{T}/{d}/voices.bin',tokens=f'{T}/{d}/tokens.txt',data_dir=f'{T}/{d}/espeak-ng-data',**extra),num_threads=4)))
def pip(d):
    onnx=[f for f in os.listdir(f'{T}/{d}') if f.endswith('.onnx')][0]
    return so.OfflineTts(so.OfflineTtsConfig(model=so.OfflineTtsModelConfig(vits=so.OfflineTtsVitsModelConfig(
        model=f'{T}/{d}/{onnx}',tokens=f'{T}/{d}/tokens.txt',data_dir=f'{T}/{d}/espeak-ng-data'),num_threads=4)))
k1=kok('kokoro-multi-lang-v1_0',dict(lexicon=f'{T}/kokoro-multi-lang-v1_0/lexicon-us-en.txt,/tmp/asrwork/extra-lex.txt'))

ONES='zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen'.split()
TENS='_ _ twenty thirty forty fifty sixty seventy eighty ninety'.split()
def w(n):
    if n<20: return ONES[n]
    if n<100: return TENS[n//10]+('' if n%10==0 else ' '+ONES[n%10])
    if n<1000: return ONES[n//100]+' hundred'+('' if n%100==0 else ' and '+w(n%100))
    return w(n//1000)+' thousand'+('' if n%1000==0 else (' and ' if n%1000<100 else ' ')+w(n%1000))
import re
def norm(t): return re.sub(r'\d+',lambda m:w(int(m.group())),t).replace('AED','A E D').replace('KP','K P').replace('DEWA','Dewa').replace('ADNOC','Adnoc').replace('IKEA','Ikea').replace('DG','D G').replace('NBD','N B D')
voices=[('us_f',k1,3),('us_m',k1,16),('gb_f',k1,21),('gb_m',k1,26),('in_f',k1,31),('in_m',k1,33),('in_m2',k1,34),
        ('us_f2',k1,2),('gb_m2',k1,27),('gb_f2',k1,22)]
rng=np.random.default_rng(7)
for name,tts,sid in voices:
    for r in rows:
        a=tts.generate(norm(r['text']),sid=sid,speed=1.0)
        x=np.array(a.samples,dtype=np.float32)
        x=ss.resample_poly(x,16000,a.sample_rate).astype(np.float32)
        x=np.concatenate([np.zeros(4000,np.float32),x,np.zeros(4000,np.float32)])
        sf.write(f"{out}/{r['id']}_{name}_clean.wav",x,16000)
        # cafe-like noise: pink-ish noise at 10 dB SNR
        n=rng.standard_normal(len(x)).astype(np.float32); n=ss.lfilter([1],[1,-0.95],n).astype(np.float32)
        p=np.mean(x**2); n*=np.sqrt(p/ (10**(10/10)) / np.mean(n**2))
        sf.write(f"{out}/{r['id']}_{name}_noisy.wav",(x+n).astype(np.float32),16000)
    print('done',name,flush=True)
