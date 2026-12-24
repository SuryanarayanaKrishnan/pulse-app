# -*- coding: utf-8 -*-
"""Made-up shops, people and side remarks, so that the nets learn from where a
name stands and not from the names themselves."""
sp = lambda s: [x.strip() for x in s.replace('\n', '|').split('|') if x.strip()]
W1 = """golden silver copper iron royal grand little big happy lazy hungry blue green red black white pink purple orange wild quiet secret hidden lucky smart quick fresh pure sweet salty spicy smoky crispy urban modern classic old new ancient northern southern eastern western sunny misty rainy frosty desert ocean river mountain garden island city village corner central prime elite noble gentle brave clever honest simple perfect magic crystal velvet silk cotton wooden stone brick marble rusty broken flying dancing singing laughing sleeping running rolling burning melting floating paper glass pepper ginger lemon mango peach cherry olive mint basil saffron cinnamon vanilla honey sugar cocoa coconut almond walnut maple cedar palm lotus jasmine rose lily daisy tulip orchid fox bear wolf lion tiger falcon eagle owl raven crow sparrow peacock camel horse pony rabbit turtle dolphin whale pet baby kids family uncle aunty mama papa chef captain doctor professor sultan prince king queen star moon sun sky cloud thunder rainbow pearl ruby diamond emerald amber coral""".split()
W2 = """kitchen house table spoon fork plate pot pan kettle oven grill griddle hearth fire smoke bakery bakehouse cafe coffee roasters brew brewery tea room bar lounge bistro diner canteen cafeteria restaurant eatery shack hut cabin barn farm garden market mart supermarket hypermarket grocery stores store shop boutique closet wardrobe thread needle thimble tailors textiles fabrics fashion shoes jewellers opticals optics vision pharmacy chemist clinic dental hospital polyclinic care wellness spa salon studio barbers cuts beauty gym fitness club arena academy institute school nursery books bookshop library stationery print press photo electronics mobiles computers tech gadgets hardware tools paints furniture homes living decor lights flowers florist gifts toys games play world zone point place corner square plaza centre hub spot station garage motors auto tyres workshop laundry cleaners wash express delivery travel tours holidays rentals trading traders enterprises services company brothers sons and co trail explorers""".split()
W2C = dict(dining='kitchen table grill bakery bakehouse cafe coffee roasters tea bistro diner canteen cafeteria restaurant eatery shack hearth brew oven kettle sweets dhaba tandoor biryani pizza burgers noodles'.split(), groceries='mart supermarket hypermarket grocery greens vegetables butchery foods'.split(), shopping='boutique textiles fabrics fashion shoes jewellers electronics mobiles computers gadgets furniture decor toys gifts closet wardrobe perfumes'.split(), health='pharmacy chemist clinic dental hospital polyclinic opticals gym fitness medical'.split(), transport='garage motors auto tyres petrol taxi cabs'.split(), education='academy institute school nursery books bookshop'.split(), travel='travels tours holidays airways hotel resort'.split(), entertainment='cinema bowling arcade zoo theatre'.split())
ENDC = {w: c for c, l in W2C.items() for w in l}
AL = "noor safa marwa madina reem fanar hana amal salam baraka rawda bustan qasr jazeera khaleej wadi najma hilal shams qamar badr zahra yasmin rayhan manara falah huda ihsan karam nakheel waha sahra bahar mina reef dar bait ansari futtaim habtoor ghurair rostamani rayyan tayebat hallab maha dana lulua mansoor kabeer jadeed arabi sharq gharb shifa aman waleed naseem".split()
FIRST = """aarav aditya akash amit ananya anil anjali arun ashok bhavna chetan dev dinesh divya farhan gaurav geeta harish harsh isha jaya karthik kavita komal lakshmi mahesh manish manoj meena mohan mukesh naveen neeraj nisha nitin pankaj pooja pradeep prakash rajesh rakesh ramesh rashmi ravi rekha ritu rohit sachin sandeep sanjana santosh shreya shweta sneha sonia sunil suresh swati tanvi varun vijay vinod yash
 abdul adnan amina asma bilal dana faisal farah hamad hamza hana huda ibrahim ismail jamal jasim karim khadija latifa mahmoud majid maryam mohammed mustafa nadia nasser osama rania rashid reem saeed salma sami samira tariq walid yasmin yusuf zain zainab
 adam alex amy andrew anna ben carlos chris daniel david emma eric george grace hannah harry jack james jenny jessica joan joseph joshua julia karen kate kevin laura leo liam linda lucy luke mark martin mary matt michael mike nancy nick olivia patrick peter rachel rebecca robert rose ryan sam sarah simon sophie stephen steve susan thomas tim tony victoria william
 angelo bong carlo cherry chidi dodong efe emeka femi jomar kamau kwame lito marites ngozi njoroge nneka otieno rizal tunde wanjiku yaw zanele thabo pieter johan""".split()
LAST = "sharma gupta verma singh patel shah mehta nair menon pillai reddy rao iyer kapoor malhotra khanna chopra agarwal jain bansal mishra pandey tiwari khan ahmed hussain ali hassan rahman malik butt chaudhry farooq mathew thomas varghese fernandes dsouza smith brown jones wilson taylor clark lewis santos reyes cruz garcia".split()
DESI = "bhavan bhojnalaya sweets dhaba tiffin mess hotel store stores medical medicos kirana traders textiles saree jewellers cloth house tea stall chaat corner paan bhandar mithai bakery electronics opticals garage auto nursery classes coaching boutique parlour emporium".split()
DESIC = dict(bhavan='dining', bhojnalaya='dining', sweets='dining', dhaba='dining', tiffin='dining', mess='dining', medical='health', medicos='health', kirana='groceries', textiles='shopping', saree='shopping', jewellers='shopping', chaat='dining', mithai='dining', bakery='dining', electronics='shopping', opticals='health', garage='transport', classes='education', coaching='education', boutique='shopping')
DESIN = "shree sai ganesh krishna lakshmi balaji annapurna santosh anand bombay delhi madras punjab rajdhani mahalaxmi durga shiv ram hari om jai new royal vishal kesar chandni moti heera navrang swagat apna desi purani dilli lucknowi hyderabadi malabar calicut kerala konkan gujarat kathiyawadi amritsari pind bawarchi paradise shalimar taj mughal nawab zaika lazeez dawat".split()
SYL = "ka ba za mo ri lu ta ne vo shi pa do li ra fu ke no mi sa go ju ve xi ya lo te".split()
HI_FIRST = "राजेश सुरेश महेश रमेश मुकेश दिनेश अनिल सुनील विजय अजय संजय मनोज विनोद अशोक प्रकाश राकेश मोहन सोहन गीता सीता रेखा सुनीता कविता मीना पूनम ज्योति नेहा स्वाति श्वेता रोहित मोहित अमित सुमित विकास आकाश आदित्य करण इमरान सलीम फैजान आयशा शबाना नसीम हामिद यूसुफ".split()
HI_A = "श्री गणेश साईं कृष्णा लक्ष्मी बालाजी अन्नपूर्णा संतोष आनंद शर्मा गुप्ता वर्मा अग्रवाल यादव मिश्रा सिंह चौधरी खान राज दुर्गा शिव राम न्यू रॉयल दिल्ली पंजाबी राजस्थानी केसर चांदनी मोती नवरंग स्वागत अपना देसी अमृतसरी लखनवी हैदराबादी गोल्डन सिटी मॉडर्न नेशनल".split()
HI_B = {'भंडार': None, 'स्टोर': None, 'ढाबा': 'dining', 'मेडिकल': 'health', 'मिष्ठान': 'dining', 'भोजनालय': 'dining', 'रेस्टोरेंट': 'dining', 'होटल': None, 'टेक्सटाइल': 'shopping', 'ज्वेलर्स': 'shopping', 'इलेक्ट्रॉनिक्स': 'shopping', 'बेकरी': 'dining', 'स्वीट्स': 'dining', 'किराना': 'groceries', 'मार्ट': 'groceries', 'गैराज': 'transport', 'क्लिनिक': 'health', 'वस्त्रालय': 'shopping', 'टेलर्स': None, 'सैलून': None, 'कोचिंग': 'education', 'टी स्टॉल': 'dining', 'चाट भंडार': 'dining', 'की दुकान': None}
AR_T = {'مطعم': 'dining', 'كافيه': 'dining', 'مقهى': 'dining', 'كافتيريا': 'dining', 'مخبز': 'dining', 'حلويات': 'dining', 'مشاوي': 'dining', 'بقالة': 'groceries', 'سوبرماركت': 'groceries', 'صيدلية': 'health', 'عيادة': 'health', 'مستشفى': 'health', 'محل': None, 'صالون': None, 'مغسلة': None, 'كراج': 'transport', 'مكتبة': 'education', 'بوتيك': 'shopping', 'معرض': 'shopping', 'مؤسسة': None, 'خياط': None, 'محمصة': 'dining', 'ملحمة': 'groceries', 'مفروشات': 'shopping', 'مجوهرات': 'shopping', 'عطور': 'shopping'}
AR_N = "النور الصفا المروة المدينة الريم الفنار الهنا الأمل السلام البركة الروضة البستان القصر الجزيرة الخليج الوادي النجمة الهلال الشمس القمر البدر الزهراء الياسمين الريحان المنارة الفلاح الهدى الكرم النخيل الواحة الصحراء البحر الميناء الريف الأنصاري الشام بيروت بغداد القاهرة الدار الأصيل الملكي الذهبي الأندلس دمشق حلب صنعاء الشيخ أبو خالد أبو علي أم حسن السعادة الوردة الفيروز الأصدقاء الشباب".split()
AR_N = [a for a in AR_N if a not in ('أبو', 'أم')] + ['أبو خالد', 'أبو علي', 'أم حسن', 'أبو شادي', 'علي', 'سارة', 'فاطمة', 'عمر']
AR_FIRST = "سعيد راشد ماجد سلطان حمد محمد أحمد إبراهيم مصطفى محمود طارق وليد كريم ياسر هاني رامي زياد سامي نبيل فهد ناصر منصور جاسم بدر هدى منى ريم هند سلمى دينا رانيا نادية لطيفة شيخة موزة عفراء أمل نور ياسمين زينب خديجة".split()

def shop(b, r):
    """A shop nobody knows, and what it sells when its name says so."""
    c = r.choice
    if b == 'hi':
        if r.random() < .12: return c(HI_FIRST) + ' की दुकान', None
        e = c(list(HI_B)); return c(HI_A) + ' ' + (c(HI_A) + ' ' if r.random() < .15 else '') + e, HI_B[e]
    if b == 'ar':
        x = r.random()
        if x < .7: t = c(list(AR_T)); return t + ' ' + c(AR_N), AR_T[t]
        return c(AR_N) + (' ' + c(['مارت', 'ستور', 'كافيه', 'سنتر', 'اكسبرس']) if x < .85 else ''), None
    x = r.random()
    if x < .27: e = c(W2); return f'{c(W1)} {e}', ENDC.get(e)
    if x < .33: e = c(W2); return f'the {c(W1)} {e}', ENDC.get(e)
    if x < .40: return f'{c(W1)} and {c(W1)}', None
    if x < .46: return f'{c(W1)} {c(W1)}', None
    if x < .54: e = c(W2); return f'al {c(AL)} {e}', ENDC.get(e)
    if x < .59: return f'al {c(AL)}', None
    if x < .67: e = c(W2); return f"{c(FIRST + 'ali sara omar rahul priya fatima deepak'.split())}{c(['s', ''])} {e}", ENDC.get(e)
    if x < .71: return f'{c(FIRST)} and {c(FIRST + ["sons", "co", "brothers"])}', None
    if x < .75: e = c(W2); return f'{c(LAST)} {e}', ENDC.get(e)
    if x < .84: e = c(DESI); return f'{c(DESIN + LAST)} {e}', DESIC.get(e)
    if x < .88: return c(DESIN) + ' ' + c(DESIN), None
    if x < .95: return ''.join(c(SYL) for _ in range(r.choice([2, 3, 3, 4]))) + c(['', '', 'n', 'r', 's', 'x']), None
    return c(W1), None
def person(b, r): return r.choice({'hi': HI_FIRST, 'ar': AR_FIRST}.get(b, FIRST))

# Things said around a command that change nothing.
CTX = {
'en': sp("""what a day|long day today|so anyway|guess what|you wont believe this|right|okay listen|before i forget|quick one|let me tell you|the kids were hungry|it was raining|it was so hot|i was starving|we were late|i was in a rush|the car was empty|my phone died|there was no parking|the fridge was empty|the baby was crying|i missed the bus|i missed the metro|my mother came to visit|we had guests|it was my turn|after work|after the gym|on the way home|on my way to work|during lunch break|after the movie|before the meeting|i was at {loc}|so i was at {loc}|we went to {loc}|i went to {loc}|just came back from {loc}|i just got home|i am at {loc} now|my wife asked me|the boss was not there|as usual|because why not|finally did it|well|honestly|hi there|good morning|okay so today|last thing|one more thing|also|by the way|i know i know|dont be angry|dont tell my wife|dear app|hello pulse|excuse me|there was a big queue|they had a sale|it was a friends birthday|my son needed it for school|had a craving|forgot my lunch at home"""),
'hinglish': sp("""arre yaar|sun na|ek minute|bhai sun|kya batau|aaj to|bahut bhookh lagi thi|baarish ho rahi thi|ghar pe kuch nahi tha|bachhe zid kar rahe the|mehman aaye the|office se aate hue|gym ke baad|raste mein|{loc} gaya tha|{loc} gaye the|{loc} mein tha|late ho gaya tha|bus nikal gayi thi|mummy ne bola tha|achha sun|haan to|waise|bhoolne se pehle|jaldi se|ek aur|pata hai kya|bahut garmi thi|petrol khatam tha|doston ke saath tha"""),
'ar': sp("""يا اخي|اسمع|طيب اسمع|قبل لا انسى|على فكره|كنت جوعان|كان الجو حر|كنت في {loc}|رحت {loc}|رحنا {loc}|كنا في {loc}|بعد الدوام|بعد الجيم|في الطريق|العيال كانوا جوعانين|عندنا ضيوف|فاتني الباص|والله تعبت اليوم|كالعاده|واخيرا|يوم طويل|صباح الخير|بسرعه|بعد اذنك"""),}
CTX['hi'] = sp("""अरे यार|सुनो|एक मिनट|बहुत भूख लगी थी|बारिश हो रही थी|घर पर कुछ नहीं था|मेहमान आए थे|ऑफिस से आते हुए|रास्ते में|{loc} गया था|{loc} गए थे|अच्छा सुनो|हां तो|वैसे|भूलने से पहले|जल्दी से|एक और|बहुत गर्मी थी|नमस्ते|बेटा सुनो|मम्मी ने बोला था""")
CTX['other'] = CTX['en'] + sp("""eh boss|aiyo|naku|hay naku|abeg|oga|machane|da|sir|madam|kuya|ate|wah|yalla habibi|eish""")
REM = {
'en': sp("""dont judge me|my fault|totally worth it|not worth it|never again|robbery|daylight robbery|can you believe it|crazy prices|so expensive|not bad|pretty cheap|for work|for the house|for the kids|because i was tired|because i was hungry|because i missed the bus|thank you|thats all|and thats it|i think|if i remember right|just so you know|please|yeah|oh well|what can i do|it was delicious|it was cold though|highly recommend|better than last time|as always|i really needed it|long overdue|and it was packed|and they were slow|the usual|very nice place|with free delivery|including delivery|including tip|tip included|vat included|after discount|on sale|half price|before going home|on the way home|then i went home|you know how it is|sorry for the late entry|put it in|write it down|add it please|note it|before i forget|ok|alright|the kids loved it|she was happy|good quality|apparently its a bargain|well done me|let me save it|for december|for this month"""),
'hinglish': sp("""bahut mehnga hai yaar|kya karu|zaroori tha|likh lo|likh do|note kar lo|add kar do|daal do|bhool na jaun|thik hai|bas itna hi|mazaa aa gaya|accha tha|sasta mila|offer tha|discount ke baad|delivery ke saath|ghar ke liye|office ke liye|bachhon ke liye|hamesha ki tarah|is mahine ka|december ka|yaar|na|pakka|jaldi mein tha|lootere hain|bas|shukriya"""),
'ar': sp("""غالي والله|نار الاسعار|يستاهل|ما يستاهل|سجلها|حطها عندك|لا تنسى|شكرا|بس|والله|رخيص|مع التوصيل|بعد الخصم|للبيت|للشغل|للعيال|كالعاده|كان لذيذ|وبس|حق هالشهر|حق ديسمبر|يعني|شو اسوي|سرقه|لو سمحت"""),}
REM['hi'] = sp("""बहुत महंगा है|क्या करूं|ज़रूरी था|लिख लो|लिख दो|नोट कर लो|जोड़ दो|ठीक है|बस इतना ही|मज़ा आ गया|अच्छा था|सस्ता मिला|घर के लिए|बच्चों के लिए|हमेशा की तरह|इस महीने का|जी|धन्यवाद|भगवान भला करे""")
REM['other'] = REM['en'] + sp("""lah|only|po|lang|o|abeg|da|sia|hey|walang hiya|naman""")

# Parts of a payment, put together in any order.
PARTS = {
'en': dict(
 what=sp("""{thing}|{thing}|a {thing}|some {thing}|(bought|got|picked up|had|grabbed|ordered|needed|paid for|treated myself to) (a |some |my |the |){thing}|{thing} for (the kids|the house|my wife|my mum|work|the baby|my son|a friend|the office|the car)|{thing} and {thing2}"""),
 where=sp("""at {shop}|from {shop}|in {shop}|{shop}|{shop}|{shop} in {loc}|at {shop} {loc}|(went to|stopped at|ended up at|popped into|was at|we ate at|tried|we tried|visited|passed by) {shop}|{shop} this time|at {shop} again|near {loc}|in {loc}|at {loc}"""),
 amt=sp("""{amt}|{amt}|{amt}|for {amt}|it was {amt}|it came to {amt}|cost me {amt}|that was {amt}|i paid {amt}|paid {amt}|total {amt}|total was {amt}|(the |)(bill|damage) (was|came to) {amt}|{amt} in total|set me back {amt}|around {amt}|(they|he) (charged|took) {amt}|{amt} all in|{amt} gone|it cost {amt}|ended up paying {amt}"""),
 card=sp("""on (my |the |){card}|with (my |the |){card}|used {card}|paid by {card}|(in|with|by) cash|cash|by card|on apple pay"""),
 split=sp("""split with {per}|with {per} half half|{per} pays half|between me and {per}|{per} and {per2} were there split it|shared with {per}|{per} will give me half|{per} owes me half|split it with {per} and {per2}|me {per} and {per2} equally|(half|part) is {per}s|{per} paid half is mine""")),
'hinglish': dict(
 what=sp("""{thing}|{thing}|{thing} (liya|li|liye|khaya|khayi|kharida|mangwaya)|{thing} ke liye|(mummy|bachhon|ghar|office|biwi) ke liye {thing}|{thing} aur {thing2}|{thing} ka"""),
 where=sp("""{shop} mein|{shop} se|{shop} pe|{shop}|{shop} (gaya tha|gaye the|gayi thi)|{loc} wale {shop} se|{shop} {loc}|{loc} mein|{loc} se"""),
 amt=sp("""{amt}|{amt}|{amt} (lage|diye|lag gaye|gaye|kharch hue|hua|ka|ki|ka bill|de diye|udd gaye)|total {amt}|bill {amt} (aaya|)"""),
 card=sp("""{card} se|{card} pe|cash mein|cash diya|card se"""),
 split=sp("""{per} ke saath aadha aadha|{per} aur main half half|{per} ke saath split karo|{per} aur {per2} bhi the barabar baant do|aadha {per} ka|{per} aadha dega""")),
'ar': dict(
 what=sp("""{thing}|{thing}|(شريت|اشتريت|خذت|جبت|طلبت) {thing}|{thing} و{thing2}|{thing} (للبيت|للعيال|لامي|للشغل)"""),
 where=sp("""من {shop}|في {shop}|عند {shop}|{shop}|{shop} {loc}|{shop} في {loc}|في {loc}|من {loc}|(رحت|رحنا|مريت على) {shop}"""),
 amt=sp("""{amt}|ب{amt}|ب{amt}|(دفعت|كلفني|طلع|وصل|الحساب|المجموع|الفاتوره) {amt}"""),
 card=sp("""ب{card}|على {card}|من {card}|كاش|بالبطاقه|نقد"""),
 split=sp("""بالنص مع {per}|بيني وبين {per}|قسمها مع {per}|انا و{per} نص نص|نصها على {per}""")),}
PARTS['other'] = {k: v + ['{thing} lah', '{thing} po'] if k == 'what' else v + ['sa {shop}', '{shop} there'] if k == 'where' else v + ['{amt} only', '{amt} only lah', '{amt} po'] if k == 'amt' else v for k, v in PARTS['en'].items()}
def compose(lang, r):
    P = PARTS['hinglish' if lang == 'hi' else lang]; c = r.choice; x = r.random()
    def one(split=False, card=.2):
        k = ['amt']; y = r.random()
        k += ['what', 'where'] if y < .5 else ['where'] if y < .8 else ['what']
        if r.random() < card: k.append('card')
        r.shuffle(k)
        if split: k.append('split')
        return ' '.join(c(P[q]) for q in k), '-'.join(k)
    j = {'en': [' and ', ' then ', ' and then ', ' ', ' plus ', ' also ', ' and also '], 'ar': [' و', ' وبعدين ', ' ', ' وبعدها ']}.get(lang if lang != 'other' else 'en', [' aur ', ' phir ', ' ', ' uske baad '])
    if x < .62: s, k = one()
    elif x < .8: s, k = one(True, .05)
    else:
        a, b = one(card=0), one(card=0); s = a[0] + c(j) + b[0]; k = a[1] + '+' + b[1]
    if r.random() < .3: s = '{day} ' + s if r.random() < .6 else s + ' {day}'
    return s, k
