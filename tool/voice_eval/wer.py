import json,glob,csv,re,sys
sys.path.insert(0,'/tmp/asrwork'); exec(open('/tmp/asrwork/norm.py').read())
import jiwer
ref={r['id']:r for r in csv.DictReader(open('/tmp/asrwork/sentences.tsv'),delimiter='\t')}
def N(t):
    t=re.sub(r'(\d),(\d)',r'\1\2',t)
    t=re.sub(r'\d+',lambda m:' '+w(int(m.group()))+' ',t).lower()
    t=re.sub(r'\ba\.?\s*e\.?\s*d\b\.?','aed',t); t=t.replace("'",'')
    t=re.sub(r'[^a-z ]',' ',t); t=re.sub(r'\ba e d\b','aed',t); t=re.sub(r'\bk p\b','kp',t)
    return ' '.join(t.split())
rows=[]
for f in sorted(glob.glob('/tmp/asrwork/hyp_*.json')):
    j=json.load(open(f)); h=j['hyp']
    def wer(sel):
        ks=[k for k in h if sel(k)]
        return jiwer.wer([N(ref[k.split('_')[0]]['text']) for k in ks],[N(h[k]) or 'x' for k in ks])
    rows.append((j['model'],len(h),j['rtf'],wer(lambda k:k.endswith('clean')),wer(lambda k:k.endswith('noisy')),wer(lambda k:'_in_' in k)))
for r in rows: print('%-60s n=%d RTF=%.3f WERclean=%.1f%% WERnoisy=%.1f%% WERindian=%.1f%%'%(r[0],r[1],r[2],100*r[3],100*r[4],100*r[5]))
