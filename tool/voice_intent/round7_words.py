# -*- coding: utf-8 -*-
"""Words added after the sixth blind round: everyday services and things,
shops in Hindi and Arabic letters, dirhams as heard."""
SHOPS = """Half Million|dining|half million,هاف مليون,هالف مليون
A2B|dining|a2b,a 2 b,a two b,a to b,adyar ananda bhavan,ए टू बी
Mother Dairy|groceries|mother dairy,mother diary,मदर डेयरी,मदर डेरी
Amul|groceries|amul,अमूल
Blinkit|groceries|blinkit,ब्लिंकिट,ब्लिंकइट
Zepto|groceries|zepto,ज़ेप्टो,जेप्टो,सेप्टो,ज़ेपटो
Day to Day|shopping|day to day,day two day,डे टू डे,डे टु डे,داي تو داي
Magic Planet|entertainment|magic planet,ماجيك بلانيت,ماجيك بلانت,मैजिक प्लैनेट
KidZania|entertainment|kidzania,kid zania,كيدزانيا
Botim|telecom|botim,bo tim,بوتيم,बोटिम,बोटीम
Etisalat|telecom|etisalat,اتصالات,एतिसलात,एतिसालात,इतिसलात
Bata|shopping|bata,باتا,बाटा
Bakemart|dining|bakemart,bake mart
Bloomsburys|dining|bloomsburys,bloomsbury,blooms burys
Reliance Smart|groceries|reliance smart,reliance fresh,रिलायंस स्मार्ट,रिलायंस फ्रेश"""
THINGS = """shopping|school shoes,school shoe,kids school shoes,kids school bag,boys school shoes,girls school shoes,school bag,school bags,schoolbag,school uniform,school uniforms,kapdon pe,kapdon par,kapdon,kapdo,कपड़ों पर,कपड़ों,curtain,curtains,kurti,kurtis,kurta,kurtas,कुर्ती,कुर्ता,कुर्ते,jhola,power bank,charger cable
dining|takeaway,takeaways,take away,takeout,takeouts,golgappe,golgappa,gol gappe,pani puri,panipuri,गोलगप्पे,गोल गप्पे,पानी पूरी,vada pav,vadapav,wada pav,वड़ा पाव,वडा पाव,pav bhaji,पाव भाजी,khaane pe,khane pe,khaane par,khane par,khaane ka,bahar khaane,bahar khana,खाने पर,खाने पे,बाहर खाने,ramen,sushi,سوشي,رامن,البوشار,بوشار,فشار
groceries|parchoon,परचून,किराना,किराने
utilities|كهربا البيت
telecom|day bundle,data bundle,to bundle,شحن رصيد,تعبيه رصيد
transport|bus fare,metro fare"""
CUR = dict(AED='देर हम|दे रहम|देरहम|तिरहम|दर हम|दिर हम|तीरहम|द्राम|दराम')
GONE = ['اوبر للمطار']
def add(L):
    have = {l.split('|')[0]: l for l in L.SHOPS_RAW.strip().splitlines()}
    rows = []
    for l in SHOPS.splitlines():
        n, c, al = l.split('|')
        if n in have:
            o = have[n].split('|'); old = o[2].split(',')
            have[n] = '|'.join(o[:2] + [','.join(old + [w for w in al.split(',') if w not in old])])
        else: rows.append(l)
    L.SHOPS_RAW = '\n'.join(list(have.values()) + rows)
    for g in GONE: L.THINGS_RAW = L.THINGS_RAW.replace(g + ',', '')
    L.THINGS_RAW += '\n' + THINGS
    for k, v in CUR.items():
        l = L.CUR.setdefault(k, []); l += [w for w in v.split('|') if w not in l]
