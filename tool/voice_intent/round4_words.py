# -*- coding: utf-8 -*-
"""Words added after the third blind round: other currencies, banks and names
as recognisers write them, screens and periods in Hindi, everyday words."""
CUR = dict(
 HKD='hkd|hk dollars|hk dollar|hong kong dollars|hong kong dollar|हांगकांग डॉलर', SGD='sgd|sing dollars|sing dollar|singapore dollars|singapore dollar|सिंगापुर डॉलर|دولار سنغافوري',
 GHS='cedis|cedi|ghana cedis|ghana cedi|ghs', JPY='yen|japanese yen|jpy|येन|ين|ين ياباني', CNY='yuan|rmb|renminbi|chinese yuan', TRY='turkish lira|turkish liras|lira|liras|ليره تركيه|ليره',
 CHF='swiss francs|swiss franc|francs|chf', MYR='ringgit|malaysian ringgit|myr', AUD='australian dollars|australian dollar|aussie dollars|aud', CAD='canadian dollars|canadian dollar',
 KWD='kuwaiti dinars|kuwaiti dinar|دينار كويتي|kwd', BHD='bahraini dinars|bahraini dinar|دينار بحريني|bhd', JOD='jordanian dinars|jordanian dinar|دينار اردني', NPR='nepali rupees|nepalese rupees|nepali rupee',
 VND='vietnamese dong|vnd', KRW='korean won|krw', GEL='georgian lari|lari', IDR='indonesian rupiah|idr', UGX='ugandan shillings', TZS='tanzanian shillings', LKR='lankan rupees', RUB='rubles|roubles|russian rubles', GBP='british pounds|pounds sterling', USD='american dollars|u s dollars', PKR='pak rupees|pakistani rupay', PHP='piso', OMR='omani rial|omani riyal|ريال عماني', QAR='ريال قطري', AED='emirati dirhams|uae dirhams', INR='रुपीस|रूपीस|रुपीज|रुपीज़|रुप्पीस|रुपिस|रुपये|रूपया')
HEARD = ['duran', 'durams', 'duram', 'durrams', 'duras', 'daras', 'diham', 'dihams', 'diharam', 'durm', 'dorams', 'dorans', 'dram', 'drams', 'dhram', 'dirum', 'dirums', 'durance', 'दिर हम', 'दिन हम', 'दिहर हम', 'दी रहम', 'दर हम', 'दिरम', 'दिराम', 'दिहम', 'देर हम', 'देरहम', 'देर', 'दिल हम', 'दीरहम', 'दिरहाम', 'दिरहंस']
RUPEES = 'repeats|repeat|rupeesi|ruby|rubies|rupis|rupes|rupies|rupi|रूपी|रुपी'
BANKS = {'Emirates NBD': 'n b dee|en b d|e n b dee|be n b d|be n b dee|m b d|e m b d|en bd|n bd|nb d|enb d|e m b dee|emirate n b d|emirates and b d|emirates mbd', 'ADCB': 'a d c p|ad c b|adcp|a d see b|eddie cb|a t c b|a d c d|abu dhabi commercial bank|एडीसीपी',
 'HDFC': 'एचटीएफसी|एच टी एफ सी|hdfcard|hdfcad|h d f see|hdfs|h d f s|hdfc bank|एचडीएफ', 'SBI': 's b eye|es b i|s p i', 'Wio': 'w e o|wioh|we o|wheo|wiiyo|वीयो|ویو', 'Mashreq': 'mashrick|mashrik|mash reek|mashrique|masrich|masriq|mashrak|मशरीक|मश्रिक'}
SCREENS = dict(subscriptions='सदस्यताएं|सदस्यता|मेरी सदस्यताएं', reports='breakdown|monthly breakdown|breakdown by month|महीने का हिसाब|मासिक रिपोर्ट', goals='मेरे लक्ष्य|बचत के लक्ष्य', splits='बंटवारा|बंटवारे|हिस्सेदारी', settings='सेटिंग पेज|सैटिंग', budget='मेरा बजट', cards='मेरे कार्ड', home='मुख्य पेज|मुख्य पृष्ठ|मुख्य स्क्रीन', activity='खर्चों की सूची|सारे खर्चे|भुगतान की सूची', statements='विवरण|खाता विवरण', wealth='कुल दौलत')
PERIODS = dict(last_year='السنه اللي طافت|العام الماضي|السنه الماضيه|السنه اللي فاتت|العام اللي فات|पिछले साल|gaye saal', last_month='الشهر اللي طاف|الشهر اللي راح', last_week='الاسبوع اللي طاف|الاسبوع اللي راح', last_3_months='last three months|last 3 months|past three months|pichle teen mahine|पिछले तीन महीने|اخر ثلاث شهور|اخر ثلاثه اشهر', last_6_months='last six months|past six months|last 6 months|pichle chhe mahine|पिछले छह महीने')
WEEKDAYS = {4: 'juma jume jumay jumma jummah jumah जुमा जुमे'}
THINGS = """health|दवाइयों,दवाइयां,दवाई,दवाओं,plasters,medical
telecom|phone load,mobile load,phone balance,phone ka balance,mobile balance,fiber,fibre,broadband
dining|boba,burger,burgers,site lunch,clinic lunch,client lunch,office lunch,school lunch,chilli crab,juice,noodles,coffees,samosas,popcorn
transport|autowala,auto wala,auto wale,auto rickshaw,rickshaw,abra,car service,car wash,غسيل الموتر,غسلت الموتر,غسيل السياره,غسلت السياره,ऑटो वाला
fixed_expenses|اجار,اجار البيت,اجار المحل,اجار الشقه
education|hostel fee,hostel fees,college fee,driving lessons,driving classes,quran teacher,quran classes,kitaab,kitaben,किताब,किताबें
dining|red bull
groceries|fish,vegetable,laundry powder,bleach,kele,santare,santra,sabzi masala,indomie,coconut"""
SHOPS = """Al Meera|groceries|al meera,almeera,al meerah
Burjeel|health|burjeel,burjeel hospital,burgeel,bergeal,burgel
PS Plus|entertainment|ps plus,playstation plus,p s plus
Roblox|entertainment|roblox,robux
AWS|other|aws,a w s,amazon web services
Trotters|shopping|trotters
Al Safeer|groceries|al safeer,al safeer hypermarket,safeer
Al Futtaim|transport|al futtaim,al futaim
Emarat|transport|emarat,imarat petrol,emarat petrol
Comptoir 102|dining|comptoir 102,comptoir one oh two,comptoir one zero two
Toit|dining|toit
RERA|other|rera"""
def add(L):
    L.CARD_PRODUCTS['noon one'] += ['मून', 'मूंन', 'नूर', 'moon', 'नन']
    for m, new in ((L.CUR, CUR), (L.BANKS, BANKS), (L.SCREENS, SCREENS)):
        for k, v in new.items():
            l = m.setdefault(k, []); l += [w for w in v.split('|') if w not in l]
    L.CUR_AFTER_NUM += [w for w in HEARD if w not in L.CUR_AFTER_NUM]
    L.RUPEE_AFTER_NUM = RUPEES.split('|')
    for k, v in PERIODS.items():
        for w in v.split('|'): L.PERIODS[w] = k
    for d, v in WEEKDAYS.items():
        for w in v.split(): L.WEEKDAYS.setdefault(w, d)
    L.THINGS_RAW += '\n' + THINGS
    L.SHOPS_RAW = '\n'.join(l + ',ubered' if l.startswith('Uber|') else l + ',careemed' if l.startswith('Careem|') else l for l in L.SHOPS_RAW.strip().splitlines())
    have = {l.split('|')[0].lower() for l in L.SHOPS_RAW.strip().splitlines()}
    L.SHOPS_RAW = L.SHOPS_RAW.strip() + '\n' + '\n'.join(l for l in SHOPS.splitlines() if l.split('|')[0].lower() not in have)
FIRST = '''arnel arlene tanvi zayd zaid faizal faisal ken jincy eilidh karim rashida moza mouza shaikha sheikha latifa salem khalid khaled omar youssef yusuf ayesha aisha fatima zainab bilal imran usman asad salman junaid nadeem rohan neha riya anita sunita deepa meera kiran vikas nikhil tarun jose ramon rodel jhun maricel rowena marlon ahmed mohamed hassan hussein layla noura mariam sana hiba dina lina tamer kareem mostafa ivan olga elena marco luca pierre chloe oliver callum fiona aileen moira hamish kwabena kofi ama abena chinedu amaka tolu bola arnold tom
सुनीता अनीता पूजा नेहा रोहित विकास मीना फैजल जिन्सी तन्वी इमरान सलमान आयशा फातिमा سالم خالد ناصر موزه شيخه عايشه مريم نوره حمدان منصور يوسف ليلى هند ساره فاطمه راشد'''.split()
