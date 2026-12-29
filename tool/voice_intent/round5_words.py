# -*- coding: utf-8 -*-
"""Words added after the fourth blind round: every way the numbers are said and
written in Arabic (Gulf, Egyptian, Levantine), Hindi, Hinglish and Punjabi,
and English numbers in Hindi letters."""
import itertools
def _x(a, b): return [p + q for p, q in itertools.product(a.split(), b.split())]
# Arabic letters here are as voiceTokens leaves them: ه for ة, ا for أ, ي for ى.
TEEN = 'طعش تعش طعشر تعشر تاشر طاشر عشر عش اشر اعش اعشر طاعش تاعش طاعشر تاعشر'
UNITS = {3: 'ثلاث ثلث ثلت تلت تلات ثلا ثل تل ثلات', 4: 'اربع اربعه ربع', 5: 'خمس خمص خمسه', 6: 'ست س سته', 7: 'سبع سبعه', 8: 'ثمان ثمن تمن تمان ثمانيه تمانيه ثم تم', 9: 'تسع تسعه'}
AR_TEENS = {
 11: 'احدعشر احدعش حداشر حداش احداشر احداش حدعشر حدعش ادعش ادعشر دعش يدعش هدعش هداشر اهدعش احدىعشر احديعشر حضاشر حضعش اهداشر',
 12: 'اثناعشر اثنعشر اثنيعشر اثنعش اثناعش اثنتعش اثناشر ثنعش ثناعش ثنعشر ثناعشر ثناشر اطنعش اطناعش اطناش اطناشر طنعش طناش طناشر اتناشر اتنعش اتناعش اتناش اتنعشر اتناعشر تناشر تنعش اصنعش اسناشر اسنعش'}
AR_TENS = {20: 'عشرين عشرون عشريين عشرينات', 30: 'ثلاثين ثلاثون تلاتين تلاتون ثلثين ثلاتين ثلاسين تلاثين سلاسين', 40: 'اربعين اربعون ربعين', 50: 'خمسين خمسون خمسيين', 60: 'ستين ستون ستيين', 70: 'سبعين سبعون', 80: 'ثمانين ثمانون تمانين تمانون ثمنين تمنين سمانين', 90: 'تسعين تسعون'}
HUND = 'ميه مايه ميت مايت مييه ماءه ميا مءه'
def arabic():
    n, hund, thou = {}, {}, {}
    for k, v in AR_TEENS.items():
        for w in v.split(): n[w] = k
    for k, v in UNITS.items():
        for w in _x(v, TEEN): n.setdefault(w, 10 + k)
        for w in _x(v.replace(' س ', ' '), HUND): hund.setdefault(w, 100 * k)
        for w in _x(v, 'تلاف تالاف تلالف الاف الف'): thou.setdefault(w, 1000 * k)
    for bad in ('ستاشره', 'سعش', 'ستعشر', 'ثلعش', 'ثلعشر', 'تلعش'): n.pop(bad, None)
    n.update({'ستعش': 16, 'ستعشر': 16, 'سطعش': 16, 'سطاشر': 16, 'صطعش': 16, 'صتعش': 16})
    for k, v in AR_TENS.items():
        for w in v.split(): n[w] = k
    n.update({'واحده': 1, 'وحده': 1, 'ثنتين': 2, 'تنتين': 2, 'اثنتين': 2, 'اتنتين': 2, 'تنين': 2, 'اثنتان': 2, 'ثلاته': 3, 'ثلث': 3, 'تلت': 3, 'اربعا': 4, 'خمسا': 5, 'ثمنيه': 8, 'تمنيه': 8, 'ثمن': 8, 'ثمانه': 8, 'تمانه': 8, 'تمان': 8, 'تماني': 8, 'عشر': 10, 'عشرا': 10})
    hund.update({w: 100 for w in 'ميه مايه مييه ماءه مءه ميت'.split()})
    hund.update({w: 200 for w in 'ميتين متين ميتان متان مايتين مايتان مييتين ميتيين ميتن مءتين ماءتين ماءتان ميتي'.split()})
    thou.update({'الف': 1000, 'الاف': 1000, 'الفا': 1000, 'تلاف': 1000, 'تالاف': 1000, 'الفين': 2000, 'الفيين': 2000, 'الفان': 2000, 'مليون': 1000000, 'ملايين': 1000000, 'مليونين': 2000000})
    return n, hund, thou
EN_HI = dict(
 one='वन', two='टू', three='थ्री थ्रि', four='फोर फॉर फ़ोर', five='फाइव फाईव फाइ', six='सिक्स', seven='सेवन सेवेन', eight='एट ऐट एईट', nine='नाइन नाईन', ten='टेन',
 eleven='इलेवन एलेवन इलेवेन', twelve='ट्वेल्व ट्वेल्थ टवेल्व ट्वेल', thirteen='थर्टीन थर्टिन', fourteen='फोर्टीन फोरटीन फॉर्टीन फोर्टिन', fifteen='फिफ्टीन फिफटीन फिफ्टिन', sixteen='सिक्सटीन सिक्स्टीन', seventeen='सेवेंटीन सेवनटीन सेवेनटीन सेवेन्टीन', eighteen='एटीन एट्टीन ऐटीन एईटीन', nineteen='नाइनटीन नाइंटीन नाइन्टीन',
 twenty='ट्वेंटी ट्वेन्टी टवेंटी ट्वंटी ट्वेनटी', thirty='थर्टी थर्टि थरटी', forty='फोर्टी फॉर्टी फोरटी फोर्टि', fifty='फिफ्टी फिफ्टि फिफटी', sixty='सिक्सटी सिक्स्टी सिक्सटि', seventy='सेवेंटी सेवन्टी सेवेन्टी सेवंटी सेवनटी', eighty='एटी ऐटी एट्टी एइटी एईटी', ninety='नाइंटी नाइन्टी नाइनटी नाईंटी',
 hundred='हंड्रेड हण्ड्रेड हन्ड्रेड हंडरेड हंड्रड', thousand='थाउजेंड थाउजंड थाउज़ेंड थाउसेंड थाउसंड थाउजैंड', million='मिलियन')
# 1..99 as also said: row number is the number; written without gaps on purpose.
HI_MORE = {1: 'ikk ikko', 2: '', 3: 'tinn', 4: 'chaaar chaur', 5: 'paanchh panjj pnj paach', 6: 'chheh chhey chey छ', 7: '', 8: 'aathh atth', 9: 'nou ', 10: 'dass',
 11: 'gyaara gyaran gyaaran igyarah gyarha gyaraan', 12: 'baaran baraan barha', 13: 'terha tehra teraah tera', 14: 'chaudaan chaudha chodah chowda', 15: 'pandhrah pandran pandraan pundrah pandrha', 16: 'solaan solha sohlah', 17: 'sattrah sattra satraan satarah satara', 18: 'atharaan atharha athaarah athaara attharaan atthaarah athra', 19: 'unnees unni unniis unis', 20: 'vih veeh beesh',
 21: 'ikis ikkiis ikki ikees', 22: 'baaees baees baiis bayis', 23: 'teees tais teees taees taeis teiis', 24: 'chaubiis chaubeis choubees choubis chaubbis', 25: 'pachchis pachis pachhees pacheesh panji', 26: 'chhabees chhabis chhabbees', 27: 'sataees sattaees sataais sattaais sattaes', 28: 'athaees atthais athaais atthaais attais attaees athaes', 29: 'unatees unatis untees unnatis untiis unteess', 30: 'teees tiis',
 31: 'ikatis ikattees ikatees iktiis', 32: 'batis batees battiis', 33: 'taintees tentis tetees teintis tentees taintiis', 34: 'chauntees chaotis choutis chountis chautiis', 35: 'paintiis pentis pentees paitis painthis', 36: 'chhatis chatis chhatees chhattees chattees', 37: 'saintiis sentis sentees saitis santis', 38: 'adtees athtis artees adatis athattis arhtis', 39: 'untaalees unchalis untalees unataalis untalish', 40: 'chaalees chalish chaaliis',
 41: 'iktalees iktaalees ikatalis ektalis', 42: 'bayaalis bayaalees byaalis bealis bayalees', 43: 'taintaalis tetalis tentalis tirtalis taintalees taitaalis tetaalis', 44: 'chauwalis chavaalis chawaalis chauaalis chouwalis chauwaalis', 45: 'paintaalis pentalis paintaalees paintalees pantalis paitaalis', 46: 'chhiyaalis chiyaalis chhialis chhiyalees chhiyaalees chialis', 47: 'saintaalis sentalis santalis saintalees saitalis', 48: 'adtaalis athtalis artaalis adtalees arhtalis adataalis', 49: 'unachas unchaas unnchas unanchaas onchas', 50: 'pachaasa pachhaas panjah pchaas pachash',
 51: 'ikyaavan ikkyavan ikavan ikyawan ikkyawan ekyavan ikawan', 52: 'baavan baawan bawann', 53: 'tirpann tirepan trepann tirpaan', 54: 'chauvann chauan  chouvan chowan', 55: 'pachpann pachapan pachwan', 56: 'chhapan chapan chhappann chhappaan', 57: 'satavan satawan sattaavan sattaawan', 58: 'athavan athawan atthaavan athaavan athaawan attavan', 59: 'unsatth unsaath unsatt unasath unsuth', 60: 'saathh saatth satth',
 61: 'iksatth iksaath iksat eksath ikasath', 62: 'basatth baasath baasat basat', 63: 'tirsatth tresatth tirsat tirasath tirsaath trisath', 64: 'chausatth chaunsath chaunsatth chausat chousath', 65: 'painsatth pensath paisatth painsat paisat', 66: 'chhiyasatth chhiyaasath chiyaasath chhiasath chhasath chiasath chhiyasat', 67: 'sarsatth sadsatth satsath sarasath sadasath', 68: 'adsatth arsatth athsath adasath arhsath', 69: 'unhatar unhattr unahattar unattar', 70: 'sattarr satar sattr',
 71: 'ikahattar ikhatar ikattar ikhattr ikahatar', 72: 'bahatar behattar bahattr bahttar behatar', 73: 'tihatar tehattar tihattr tirhattar tihotar tehatar', 74: 'chauhatar chohattar chouhattar chauhattr chauhotar', 75: 'pachhattr pachatar pichhattar pachahattar pachhtar pichatar pachettar', 76: 'chhihatar chihatar chhehattar chehattar chhiyattar chhihattr chhiattar chhahattar', 77: 'satatar sathatar satahattar satattr sattattar', 78: 'athatar athhatar athahattar athattr atthattar atthhattar', 79: 'unaasi unyasi unasii unnaasi unnyasi', 80: 'assii assee',
 81: 'ikaasi ikasi ikyaasi ikkyasi ikkasi', 82: 'bayaasi bayassi biyasi byasi bayaassi', 83: 'tiraasi tirassi terasi tiraassi', 84: 'chauraasi chaurassi chourasi chaurase', 85: 'pachaasi pachassi pichaasi pichassi pachaassi', 86: 'chhiyaasi chiyaasi chhiasi chiasi chhiyassi', 87: 'sataasi satasi sattaasi sattassi', 88: 'athaasi atthaasi attasi atthassi athassi', 89: 'navaasi nawasi nawaasi navassi', 90: 'nabbey navve nawwe nabba nabb navvey nabey',
 91: 'ikyaanve ikyanave ikanve ikkyanve ikyanwe ikaanve ikyanbe', 92: 'baanve bayanve banwe banave baanwe bayanwe', 93: 'tiraanve tiranwe tiranave teranve tiranbe', 94: 'chauraanve chauranwe chauranave chouranve chauranbe', 95: 'pachaanve panchaanve pichanve pachanwe pachanave pachanbe', 96: 'chhiyaanve chiyanve chhiyanwe chhianve chiyaanve chhiyanave', 97: 'sataanve satanve sattaanve sattanwe sattanave sattanbe', 98: 'athaanve athanve atthaanve atthanwe athanwe atthanave', 99: 'ninyaanve ninyanwe ninaanve nineanve ninyanbe ninyaanwe niniyanve ninanwe'}
HI_DEVA = {3: 'तिन', 6: 'छै छ:', 11: 'ग्यारा ग्यारह', 12: 'बारा', 14: 'चौदा', 15: 'पंद्रा पन्द्रा पंदरह पंधरा', 16: 'सोला', 17: 'सतरह सत्तरह सत्रा', 18: 'अट्ठारह अठारा अट्ठारा', 19: 'उन्निस', 20: 'बिस', 21: 'इक्किस', 22: 'बाईश', 23: 'तेईश', 25: 'पचीस पच्चिस', 26: 'छब्बिस', 27: 'सत्ताइश', 28: 'अठाईस अठाइस अट्ठाइस', 29: 'उन्तीस उनत्तीस', 33: 'तेंतीस तैतीस', 34: 'चौंतिस', 35: 'पैतीस', 37: 'सैतीस', 38: 'अड़त्तीस', 39: 'उन्तालीस उनचालीस उनतालिस', 41: 'इकतालिस', 42: 'बियालीस ब्यालीस बयालिस', 43: 'तेंतालीस तैतालीस तिरतालीस', 44: 'चव्वालीस चौंवालीस', 45: 'पैतालीस पैंतालिस', 46: 'छयालीस छियालिस', 47: 'सैतालीस', 49: 'उन्चास उंचास', 51: 'इक्यावान इकावन', 53: 'तिरेपन त्रेपन', 54: 'चौअन चव्वन', 57: 'सतावन', 58: 'अठावन', 59: 'उनसठ उंसठ', 61: 'इकसठ इकसट', 62: 'बासट', 63: 'तिरेसठ तिरसट', 64: 'चौसठ', 65: 'पैसठ', 66: 'छियासट छाछठ', 67: 'सरसठ', 69: 'उनहत्तर उन्हत्तर', 71: 'इकहतर इखत्तर', 72: 'बहतर बहात्तर', 73: 'तिहतर तेहत्तर', 74: 'चौहतर', 75: 'पचहतर पिछहत्तर पिछत्तर पछत्तर', 76: 'छिहतर छियत्तर छहत्तर छेहत्तर', 77: 'सतत्तर सतहतर', 78: 'अठत्तर अठहतर', 79: 'उनासी उन्नासी', 80: 'असी', 81: 'इकासी', 82: 'बियासी ब्यासी', 83: 'तिरयासी तेरासी', 85: 'पिचासी पच्चासी', 87: 'सतासी', 88: 'अठ्ठासी', 90: 'नब्बें नब्भे', 91: 'इक्यानबे इकानवे', 92: 'बानबे बयानवे', 93: 'तिरानबे', 94: 'चौरानबे', 95: 'पंचानबे पचानबे पिचानवे', 96: 'छियानबे', 97: 'सत्तानबे सतानवे', 98: 'अट्ठानबे अठानवे अंठानवे', 99: 'निन्यानबें निन्नानवे'}
TIMES = {'sou': 100, 'sahu': 100, 'hazaaar': 1000, 'hzar': 1000, 'hazzaar': 1000, 'hajjar': 1000, 'hazaaron': 1000, 'laakh': 100000, 'laak': 100000, 'lakhs': 100000, 'हज़ारों': 1000, 'हाजर': 1000, 'हज़ार': 1000, 'karor': 10000000}
PARTS = {'dhaayi': 2.5, 'dhaii': 2.5, 'adhaai': 2.5, 'dhayi': 2.5, 'अढ़ाई': 2.5, 'ढाइ': 2.5, 'dedhh': 1.5, 'derh': 1.5, 'daidh': 1.5, 'deydh': 1.5, 'deedh': 1.5, 'डेड़': 1.5}
MODS = {'savva': .25, 'सव्वा': .25, 'saadhey': .5, 'saarhey': .5, 'sadhey': .5, 'साडे': .5, 'साड़े': .5, 'sadde': .5, 'paunay': -.25, 'pauney': -.25, 'paone': -.25, 'पौणे': -.25}
def add(L):
    n, h, t = arabic()
    for m, new in ((L.AR, n), (L.AR_HUND, h), (L.AR_THOU, t)):
        for k, v in new.items(): m.setdefault(k, v)
    for i, r in enumerate(L.HI_LIST):
        a, b = r.split(';')
        have = {w for x in L.HI_LIST for w in x.replace(';', ',').split(',')} | set(L.MULT)
        L.HI_LIST[i] = ','.join([a] + [w for w in HI_MORE.get(i + 1, '').split() if w not in have and w.isascii()]) + ';' + ','.join([b] + [w for w in HI_DEVA.get(i + 1, '').split() if w not in have])
    L.EN_HI = {w: k for k, v in EN_HI.items() for w in v.split()}
    for m, new in ((L.MULT, TIMES), (L.HI_FRAC, PARTS), (L.HI_MOD, MODS)):
        for k, v in new.items(): m.setdefault(k, v)
    for k, v in CUR_MORE.items():
        l = L.CUR.setdefault(k, []); l += [w for w in v.split('|') if w not in l]
    rows = L.SHOPS_RAW.strip().splitlines()
    L.SHOPS_RAW = '\n'.join(r + ''.join(',' + w for w in SHOP_MORE.get(r.split('|')[0], '').split(',') if w and w not in r.split('|')[2].split(',')) for r in rows)
    L.THINGS_RAW += '\neducation|xerox,photocopy,photocopies,photostat\nother|glue sticks'
    L.HI_EN.clear(); L.MULT.pop('हंड्रेड', None); L.MULT.pop('थाउजेंड', None)
# Ideas: who gave whom, a shop's takings, family money, Punjabi and dialect forms.
CUE_MORE = dict(
 back='lauta diya|lauta diye|lauta di|lautaye|lautaane|lauta de|vapas kar|wapas kar diye|wapas kar diya|wapas kiye|wapas diye|wapas de diye|mod ditte|mod dita|utaar diya|chukta|chukta kiya|वापस किए|वापस कर दिए|वापस दे दिए|वापस मिला|लौट आए|लौटा दिया|लौटा दी|चुकता किया|उतार दिया|رجعلي|رجعتلي|رجعولي|رجع لي|ردلي|ردتلي|رديتها|رديت له|رديت لها|رجعته|رجعتله|رجعتلها|سديت|وفيت|وفاني|رجعت له|بتوعه|بتوعها|فلوسه|فلوسها|حقه|دينه|السلفه|الدين',
 negave='ne diye|ne diya|ne di|ne de diye|ne de diya|ne bheje|ne bheja|ne bhej diya|ne lauta diye|ne lautaye|ne wapas|ne mere|ne mera|ne apna|ne apne|ne pakdaye|ne ditte|se mila|se mile|se mil gaye|se aa gaye|ton mil gaye|ने दिए|ने दिया|ने दी|ने दे दिए|ने भेजे|ने भेजा|ने लौटाए|ने लौटा|ने लौट|ने वापस|ने मेरे|ने मुझे|ने अपना|से मिला|से मिले|عطاني|عطتني|اعطاني|اداني|ادتني|بعتلي|بعتتلي|حولي|حولتلي|حول لي|رسل لي|دفع لي|رجعلي|ردلي|رد لي|سددلي|وصلني من|جالي|جاني|استلمت',
 kogave='ko diye|ko diya|ko di|ko de diye|ko de diya|ko lauta|ko wapas|ko uske|ko uska|ko uski|ko bheje|ko bhej|nu ditte|nu de ditte|nu ditta|nu wapas|ka udhaar|ka udhar|को दिए|को दिया|को दी|को दे दिए|को लौटा|को वापस|को उसके|को भेजे|का उधार|عطيته|عطيتها|عطيتهم|اعطيته|اعطيتها|اديته|اديتها|اديتهم|اعطيتهم|عطيت|اديت|سلمت|رديت|رجعت|دفعت له|دفعت لها|دفعتله|حولت له|حولت لها|حولتله|بعتله|بعتت',
 family='husband|wife|shauhar|miyan|pati|patni|biwi|papa|mummy|abbu|ammi|abba|amma|beta ne|bete ne|beti ne|nana|nani|dada|dadi|saas|sasur|chachu|chacha|mama ne|पति|पत्नी|पापा|मम्मी|पिताजी|पिता|माँ|मां|बेटे ने|बेटी ने|दादा|दादी|नाना|नानी|ससुर|सास|मामा ने|زوجي|ريلي|جوزي|زوجتي|ابوي|امي|بابا|ماما|جدي|جدتي|خالي|عمي|ولدي|بنتي',
 household='ghar kharch|ghar kharche|ghar ke kharche|ghar ka kharcha|mahine ka kharcha|kharche ke liye|ghar chalane|jeb kharch|pocket money|eidi|shagun|घर खर्च|घर के खर्च|महीने का खर्चा|जेब खर्च|शगुन|مصروف البيت|حق البيت|مصروف الشهر|عيديه|مصروفي وصل|housekeeping|house money',
 takings='dukaan ki sale|dukan ki sale|dukaan ki kamai|ki sale|ki bikri|di vikri|vikri|bikri hui|galla|galle|kamaye|kama liye|kamai|customer ne|client ne|grahak ne|kirayedar ne|sale hui|की सेल|की बिक्री|बिक्री|गल्ला|गल्ले|कमाए|कमाई|धंधा|ग्राहक ने|किरायेदार ने|किराएदार ने|बेचा|बेचकर|مبيعات|المبيعات|دخل المحل|بعنا|بعت|الزبون|العميل|المستاجر|المحل دخل|كسبت|طلعنا|ارباح|bikri|takings|sales today|todays sales|shop made|till took',
 spent='ditte|ditta|ditti|de ditte|de ditti|laya|layi|le aaya|badla|badli|karwayi|banwaya|silwaya|dikhaya|khilayi|bhari|bhar di|badalwaya|chadhaye|दिलाया|बदलवाया|बनवाया|कराई|कराया|मंगाई|मंगवाई|लीं|ली|جبت|جبنا|تغدينا|تعشينا|فولت|غيرت|دافع|اشترينا|جددت',
 seller='kilo|kilo de|dena bhaiya|kam nahi hoga|last price|kaunsa karwana|karwaogi|किलो|कम नहीं होगा|सूट|दे दूँगा|دا اخر سعر|اخر سعر|تعال|الكيلو|كاش ولا بطاقه',
 news='khabar|khabron|samachar|bhaav|bhav|daam|sensex|nifty|sasta hua|mehnga hua|par band|समाचार|खबर|ख़बर|भाव|दाम|सस्ता|सस्ती|महंगा|महंगी|महँगी|اخبار|نشره|ارتفع|انخفض|الذهب|النفط|الموشر|نزل سعر',
 dose='tablet|goli|dawai khane|do baar|teen baar|din mein do|khane ke baad|subah shaam|गोली|दिन में|खाने के बाद|सुबह शाम|حبه|حبتين|مرات في اليوم|مرتين في اليوم|قبل الاكل|بعد الاكل|كل ثمان ساعات|تلات مرات|ثلاث مرات')
def cues(C):
    for k, v in CUE_MORE.items(): C[k] = C[k] + '|' + v if k in C else v
CUR_MORE = dict(INR='रुपिये|रूपीस|रुपीस|रूपीज|रुपीज|रुपय|रुपया|रुपियां|rupaiye|rupaiya|rupiye|rupaya|rupay|rupayye', AED='दिरहाम|दिरहम्स|दिरम|dirhaam|दिर्हम|dhirham|दरहम', EGP='جنيه مصري|جنيهات')
SHOP_MORE = {'Zomato': 'ज़ोमैटो,जोमैटो,ज़ोमाटो,जोमेटो', 'Carrefour': 'कारफ़ोर,कैरफोर,कारफोर,कैरेफोर,कार्फोर', 'Lulu': 'लूलू,लुलु,लुलो,लूलु', 'Dubai Mall': 'دبي مول'}
