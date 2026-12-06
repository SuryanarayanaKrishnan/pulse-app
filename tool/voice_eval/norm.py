import re
ONES='zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen'.split()
TENS='_ _ twenty thirty forty fifty sixty seventy eighty ninety'.split()
def w(n):
    if n<20: return ONES[n]
    if n<100: return TENS[n//10]+('' if n%10==0 else ' '+ONES[n%10])
    if n<1000: return ONES[n//100]+' hundred'+('' if n%100==0 else ' and '+w(n%100))
    return w(n//1000)+' thousand'+('' if n%1000==0 else (' and ' if n%1000<100 else ' ')+w(n%1000))
def norm(t): return re.sub(r'\d+',lambda m:w(int(m.group())),t).replace('AED','A E D').replace('KP','K P').replace('DEWA','Dewa').replace('ADNOC','Adnoc').replace('IKEA','Ikea').replace('DG','D G').replace('NBD','N B D')
