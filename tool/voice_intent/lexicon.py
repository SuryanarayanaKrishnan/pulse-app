# -*- coding: utf-8 -*-
"""Word lists. Exported to lexicon.json (the asset the Dart port reads). Surfaces are normalised on export."""
# ---- shops: canonical | category | aliases (Latin, Hindi, Arabic, sound-alikes)
SHOPS_RAW = """
Carrefour|groceries|carrefour,carrefore,care four,carry four,car four,carfour,carefour,carrfour,कैरेफोर,कारफोर,कारेफोर,कैरफोर,كارفور
Lulu|groceries|lulu,lulu hypermarket,loulou,lu lu,लुलु,लूलू,لولو
Spinneys|groceries|spinneys,spinney,spinnies,spinnys,स्पिनीज,سبينس,سبينيس
Waitrose|groceries|waitrose,wait rose,weight rose,ويتروز
Choithrams|groceries|choithrams,choithram,choitrams,choy trams,شويترام
Union Coop|groceries|union coop,union co op,union cooperative,تعاونية الاتحاد,الاتحاد التعاونية,يونيون كوب
Emirates Coop|groceries|emirates coop,emirates co op
Nesto|groceries|nesto,नेस्टो,نستو
West Zone|groceries|west zone,westzone
Al Maya|groceries|al maya,almaya,al maia
Viva|groceries|viva,viva supermarket
Grandiose|groceries|grandiose
Kibsons|groceries|kibsons,kibson,gibsons
Instashop|groceries|instashop,insta shop,انستا شوب
Geant|groceries|geant
Al Adil|groceries|al adil,al adeel
Barakat|groceries|barakat
Al Madina|groceries|al madina,madina supermarket,المدينه
Zepto|groceries|zepto,ज़ेप्टो,जेप्टो
Blinkit|groceries|blinkit,blink it,ब्लिंकिट
BigBasket|groceries|bigbasket,big basket,बिगबास्केट
DMart|groceries|dmart,d mart,डीमार्ट,डी मार्ट
Reliance Fresh|groceries|reliance fresh,reliance smart,रिलायंस फ्रेश,रिलायंस
Starbucks|dining|starbucks,star bucks,starbuck,star box,स्टारबक्स,ستاربكس
Costa|dining|costa,costa coffee,कोस्टा,كوستا
Tim Hortons|dining|tim hortons,tim horton,team hortons,tim hortens,تيم هورتنز
Talabat|dining|talabat,tala bat,tallabat,talabaat,तलाबात,तालाबात,طلبات
Deliveroo|dining|deliveroo,delivery roo,deliver roo,ديليفرو
Zomato|dining|zomato,zomatto,tomato app,ज़ोमैटो,जोमैटो,زوماتو
Swiggy|dining|swiggy,swiggi,स्विगी
Keeta|dining|keeta,keta,كيتا
Careem Food|dining|careem food
Noon Food|dining|noon food
Din Tai Fung|dining|din tai fung,dintai fung,din thai fung,ding tai fung
Zuma|dining|zuma,زوما
Nobu|dining|nobu
Coya|dining|coya
Ravi|dining|ravi restaurant,ravi
Al Safadi|dining|al safadi,safadi,الصفدي
Allo Beirut|dining|allo beirut,hello beirut,الو بيروت
Set Al Sham|dining|set al sham,sit al sham,set el sham,ست الشام
Operation Falafel|dining|operation falafel
Al Mallah|dining|al mallah
Al Ustad|dining|al ustad
Karak House|dining|karak house
Filli|dining|filli,filli cafe,feely cafe,فيلي
Shake Shack|dining|shake shack,shakeshack,shake shek
Five Guys|dining|five guys,5 guys
McDonald's|dining|mcdonalds,mcdonald,mac donalds,mcdee,mcd,मैकडोनाल्ड,मैकडॉनल्ड्स,मैकडोनाल्ड्स,ماكدونالدز,ماك
KFC|dining|kfc,k f c,केएफसी,كنتاكي
Burger King|dining|burger king,बर्गर किंग,برجر كنج
Pizza Hut|dining|pizza hut,पिज्जा हट,بيتزا هت
Domino's|dining|dominos,domino,डोमिनोज
Subway|dining|subway
Papa John's|dining|papa johns,papa john
Nando's|dining|nandos,nando
PF Chang's|dining|pf changs,pf chang,p f changs
Cheesecake Factory|dining|cheesecake factory
Texas Roadhouse|dining|texas roadhouse
Jollibee|dining|jollibee,jolly bee
Wingstop|dining|wingstop,wing stop
Pizza Express|dining|pizza express
La Petite Maison|dining|la petite maison
Chili's|dining|chilis
Paul|dining|paul bakery,paul
Salt|dining|salt
Dunkin|dining|dunkin,dunkin donuts,dunking donuts
Krispy Kreme|dining|krispy kreme
Baskin Robbins|dining|baskin robbins
Joe's Cafe|dining|joes cafe,joe and the juice
Eataly|dining|eataly
Al Baik|dining|al baik,albaik,البيك
Haldiram's|dining|haldirams,haldiram,हल्दीराम
Barista|dining|barista
Cafe Coffee Day|dining|cafe coffee day,ccd
Saravana Bhavan|dining|saravana bhavan,sarvana bhavan
Bikanervala|dining|bikanervala,bikaner wala
Chai Point|dining|chai point
Careem|transport|careem,kareem,karim,careem ride,करीम,كريم
Uber|transport|uber,oober,ऊबर,उबर,اوبر,أوبر
Ola|transport|ola cab,ola cabs,ola,ओला
Rapido|transport|rapido,रैपिडो
Yango|transport|yango,يانغو
Bolt|transport|bolt
Hala|transport|hala taxi
ADNOC|transport|adnoc,ad noc,ad knock,add knock,एडनॉक,अदनॉक,ادنوك
ENOC|transport|enoc,e noc,ee knock,एनॉक,اينوك
EPPCO|transport|eppco,epco,ep co
Emarat|transport|emarat,emarat petrol
Salik|transport|salik,saalik,saleek,सालिक,سالك
RTA|transport|rta,r t a,هيئة الطرق,هيئة الطرق والمواصلات
Nol|transport|nol card,nol,nole card,noll card,نول
Darb|transport|darb,درب
Parkin|transport|parkin,parking app,باركن
Mawaqif|transport|mawaqif,مواقف
Indian Oil|transport|indian oil,iocl
HP Petrol|transport|hp petrol,hp pump,bharat petroleum
FASTag|transport|fastag,fast tag,फास्टैग
IRCTC|travel|irctc,i r c t c
Noon|shopping|noon,noon dot com,noon com,नून,نون
Amazon|shopping|amazon,amazon ae,amazone,एमेज़ॉन,अमेज़न,अमेजन,एमेजॉन,امازون,أمازون
Flipkart|shopping|flipkart,flip kart,flip cart,फ्लिपकार्ट
Myntra|shopping|myntra,mintra,मिंत्रा
Ajio|shopping|ajio
Meesho|shopping|meesho
Nykaa|shopping|nykaa,nyka,नायका
Croma|shopping|croma,chroma
Namshi|shopping|namshi,num she,نمشي
Shein|shopping|shein,she in,sheen,شي ان
Temu|shopping|temu,تيمو
IKEA|shopping|ikea,i kea,aikea,आइकिया,इकिया,ايكيا
Zara|shopping|zara,ज़ारा,जारा,زارا
H&M|shopping|h and m,hnm,h m,एच एंड एम,اتش اند ام
Max|shopping|max fashion,max
Centrepoint|shopping|centrepoint,centerpoint,center point,سنتربوينت
Splash|shopping|splash
Sephora|shopping|sephora,سيفورا
Uniqlo|shopping|uniqlo
Nike|shopping|nike,नाइकी,نايك
Adidas|shopping|adidas,اديداس
Decathlon|shopping|decathlon,decathalon,ديكاتلون
Daiso|shopping|daiso
Sharaf DG|shopping|sharaf dg,sharaf d g,sharaf digi,شرف دي جي
Jumbo|shopping|jumbo electronics,jumbo
Emax|shopping|emax,e max
Virgin Megastore|shopping|virgin megastore
Home Centre|shopping|home centre,home center,هوم سنتر
Pan Emirates|shopping|pan emirates
Danube Home|shopping|danube home,danube
Ace|shopping|ace hardware,ace
Lifestyle|shopping|lifestyle store
Pantaloons|shopping|pantaloons
Westside|shopping|westside
Tanishq|shopping|tanishq
Dubai Mall|shopping|dubai mall,दुबई मॉल,دبي مول
Mall of the Emirates|shopping|mall of the emirates,مول الامارات
Dubai Duty Free|shopping|dubai duty free,duty free
Jarir|shopping|jarir,جرير
Apple|shopping|apple store,apple
VOX Cinemas|entertainment|vox cinemas,vox cinema,vox,fox cinemas,fox cinema,box cinemas,वॉक्स,فوكس,فوكس سينما
Reel Cinemas|entertainment|reel cinemas,reel cinema,real cinemas,real cinema,ريل سينما
Roxy|entertainment|roxy cinemas,roxy
Novo|entertainment|novo cinemas,novo
PVR|entertainment|pvr,p v r,पीवीआर
INOX|entertainment|inox,आईनॉक्स
BookMyShow|entertainment|bookmyshow,book my show,बुक माय शो
Netflix|entertainment|netflix,net flix,नेटफ्लिक्स,نتفليكس
Spotify|entertainment|spotify,spotted fly,स्पॉटिफाई,سبوتيفاي
Shahid|entertainment|shahid vip,شاهد
Anghami|entertainment|anghami,انغامي
YouTube Premium|entertainment|youtube premium,youtube,यूट्यूब,يوتيوب
Disney+|entertainment|disney plus,disney
Hotstar|entertainment|hotstar,jio hotstar,हॉटस्टार
PlayStation|entertainment|playstation,play station
Steam|entertainment|steam
Ski Dubai|entertainment|ski dubai
Global Village|entertainment|global village,القريه العالميه
Aquaventure|entertainment|aquaventure
Dubai Parks|entertainment|dubai parks
DEWA|utilities|dewa,diwa,deewa,dua bill,देवा,डीवा,ديوا
SEWA|utilities|sewa
ADDC|utilities|addc
Empower|utilities|empower
BESCOM|utilities|bescom
Adani Electricity|utilities|adani electricity
Etisalat|telecom|etisalat,eti salat,e and,एतिसलात,اتصالات
du|telecom|du bill,du recharge,du mobile,du,दू,دو
Virgin Mobile|telecom|virgin mobile
Jio|telecom|jio,jio recharge,geo recharge,जियो
Airtel|telecom|airtel,air tel,एयरटेल
Vi|telecom|vodafone
Aster Pharmacy|health|aster pharmacy,aster,استر
Life Pharmacy|health|life pharmacy,صيدلية لايف
Boots|health|boots pharmacy,boots
Bin Sina|health|bin sina,بن سينا
Medcare|health|medcare,med care
Mediclinic|health|mediclinic,medi clinic
Apollo Pharmacy|health|apollo pharmacy,apollo,अपोलो
Fitness First|health|fitness first,فتنس فيرست
GymNation|health|gymnation,gym nation
Cult.fit|health|cult fit,cult
Emirates|travel|emirates airline,emirates airlines,طيران الامارات
flydubai|travel|flydubai,fly dubai,فلاي دبي
Air Arabia|travel|air arabia,العربيه للطيران
Air India|travel|air india,एयर इंडिया
IndiGo|travel|indigo,इंडिगो
Etihad|travel|etihad,الاتحاد للطيران
Booking.com|travel|booking dot com,booking com
Airbnb|travel|airbnb,air b and b,air bnb
Agoda|travel|agoda
MakeMyTrip|travel|makemytrip,make my trip
Cleartrip|travel|cleartrip
Udemy|education|udemy
Coursera|education|coursera
ChatGPT|other|chatgpt,chat gpt
Anthropic|other|anthropic,claude
iCloud|other|icloud,i cloud
Google One|other|google one
Laundry Box|other|laundry box,washmen
Justlife|other|justlife,just life
Urban Company|other|urban company,urban clap
Tabby|other|tabby,تابي
Tamara|other|tamara,تمارا
"""
# shop surfaces that are also everyday words: only a hint
AMBIG_SHOPS = set("max paul salt ravi viva splash ace jumbo boots apple bolt steam roxy novo du ola ace hala barakat costa empower cult subway lifestyle indigo jio barista noon karim kareem kreem كريم دو شاهد درب apollo aster emarat tomato app domino claude disney ماك صلت darb danube दू e and ep co h m she in num she".split()) | {"she in","num she","e and","h m","tomato app","ep co","dua bill"}

# ---- things -> category (value: category id)
THINGS_RAW = """
groceries|grocery,groceries,grossery,vegetables,veggies,fruits,milk,bread,eggs,supermarket,hypermarket,baqala,ration,kirana,sabzi,sabji,doodh,anda,atta,chawal,phal,राशन,सब्जी,सब्ज़ी,दूध,फल,आटा,किराना,ब्रेड,अंडे,ग्रॉसरी,بقاله,خضار,خضروات,فواكه,حليب,خبز,سوبرماركت,بقاله,مقاضي,اغراض البيت,تسوق البيت,kirane,kirana saman,rashan,sabziyan,phal sabzi,meat,chicken,fish,rice,water bottles,household items,supermarket shopping,किराने,राशन पानी,सब्जियां,अंडा,दाल,चावल,मछली,चिकन,لحم,دجاج,سمك,رز,ماي,بيض,البقاله,السوبرماركت,مشتريات البيت
dining|coffee,cofee,cappuccino,latte,tea,chai,karak,karak chai,lunch,dinner,breakfast,brunch,snacks,snack,food,restaurant,cafe,shawarma,shawarmas,pizza,burger,biryani,ice cream,juice,sushi,meal,eating out,dessert,cake,sandwich,momos,dosa,samosa,khana,khaana,nashta,naashta,takeaway,food delivery,dining,dining out,eating,restaurants,paratha,falafel,manakish,mandi,hot chocolate,donuts,dates and coffee,खाना,चाय,कॉफी,कॉफ़ी,लंच,डिनर,नाश्ता,समोसा,पिज्जा,बिरयानी,शावरमा,खाने,बाहर खाना,قهوه,شاي,كرك,غدا,غداء,عشا,عشاء,فطور,ريوق,مطعم,شاورما,بيتزا,برجر,عصير,ايس كريم,اكل,الاكل,مطاعم,المطاعم,القهوه,حلويات,كيك,khane,khane peene,bahar khana,bahar ka khana,nashte,parotta,porotta,paratha,roti,thali,vada pav,pani puri,chaat,kebab,kebabs,noodles,ramen,tacos,wings,fries,chocolate,smoothie,milkshake,brownie,croissant,drinks,desserts,sweets,mithai,food court,canteen lunch,tiffin,takeout,ate,makan,mac and cheese,pasta,steak,team lunch,coffees,teas,karaks,pizzas,burgers,रेस्टोरेंट,रेस्तरां,रेस्टोरेंट का खाना,मिठाई,पराठा,डोसा,इडली,थाली,नाश्ते,जूस,आइसक्रीम,बर्गर,केक,बाहर खाने,बाहर का खाना,खाने पीने,ढाबे,कैफे,تعشينا,تعشيت,تغدينا,تغديت,تريقنا,تريقت,كباب,مشاوي,كنافه,حلى,وجبه,وجبات,سندويش,كروسان,كافيه,الكافيه,العشا,الغدا,العشاء,الغداء,الفطور,القهاوي
transport|taxi,cab,petrol,fuel,gas,diesel,parking,metro,bus,toll,ride,auto,rickshaw,car wash,transport,commute,train,tram,car service,puncture,petrol pump,taxi ride,टैक्सी,पेट्रोल,पार्किंग,मेट्रो,ऑटो,बस,تاكسي,بترول,بنزين,موقف,باركنج,مترو,مواصلات,المواصلات,باص,غسيل سياره,taxis,cabs,tyre,tyres,oil change,tel dalwaya,tel bharwaya,car repair,bike repair,petrol diesel,parking fee,parking ticket,salik recharge,metro card,gaadi ki servicing,तेल,गाड़ी,रिक्शा,डीजल,टोल,गाड़ी की सर्विस,पंचर,تكسي,التاكسي,التكسي,البترول,البنزين,ديزل,المواقف,صيانه السياره,تصليح السياره,تغيير الزيت,تاير
shopping|clothes,shoes,shirt,shirts,jeans,dress,gift,gifts,perfume,sofa,furniture,phone case,headphones,watch,laptop,shopping,flowers,toys,abaya,kapde,joote,tohfa,charger,phone cover,bag,makeup,earphones,book shelf,lamp,कपड़े,कपडे,जूते,गिफ्ट,तोहफा,शॉपिंग,ملابس,جزمه,حذاء,هديه,عطر,عبايه,ورد,شنطه,تسوق,التسوق,لبس,book on amazon,new phone,iphone,phone,mobile phone,tv,television,cover,mobile cover,sunglasses,jacket,trousers,pants,kurta,saree,sari,sneakers,socks,towels,bedsheets,curtains,kettle,mixer,microwave,vacuum cleaner,jewellery,necklace,ring,backpack,handbag,cosmetics,electronics,mobile,earbuds,speaker,ghadi,chashma,मोबाइल,फोन,चार्जर,घड़ी,साड़ी,कुर्ता,शर्ट,जींस,बैग,चश्मा,खिलौने,फर्नीचर,सोफा,परफ्यूम,हेडफोन,تلفون,جوال,لابتوب,شاحن,ساعه,نظاره,بنطلون,قميص,اثاث,كنبه,عطور,مكياج,سماعات,العاب اطفال,الملابس,الهدايا,هدايا
entertainment|movie,movies,cinema,movie tickets,movie ticket,film,concert,bowling,game,games,tickets,theme park,entertainment,fun,netflix subscription,फिल्म,मूवी,सिनेमा,فيلم,سينما,تذاكر,ترفيه,الترفيه,العاب,museum,zoo,aquarium,arcade,match tickets,concert tickets,cinema tickets,amusement park,karaoke,पिक्चर,फिल्म के टिकट,मूवी के टिकट,मूवी टिकट,गेम,कॉन्सर्ट,متحف,حديقة الحيوان,حفله,تذاكر السينما,تذاكر الفيلم,السينما
utilities|electricity,electricity bill,water bill,power bill,gas bill,utilities,utility bill,bijli,bijli ka bill,bijlee,chiller,chiller bill,gas cylinder,बिजली,बिजली का बिल,पानी का बिल,كهرباء,فاتورة الكهرباء,ماء,فاتورة الماء,الكهرباء,electricity and water,water,paani ka bill,pani ka bill,gas bill,ac bill,bill of electricity,गैस,गैस सिलेंडर,बिजली पानी,पानी,الكهربا,الماء والكهرباء,كهربا,الغاز,غاز
telecom|internet,wifi,wi fi,phone bill,mobile bill,recharge,mobile recharge,sim,data pack,broadband,रिचार्ज,फोन का बिल,मोबाइल रिचार्ज,इंटरनेट,انترنت,النت,فاتورة التلفون,رصيد,فاتورة الجوال,شحن رصيد,mobile data,phone recharge,internet bill,wifi bill,internet ka bill,phone ka bill,sim card,वाईफाई,मोबाइल का बिल,मोबाइल बिल,इंटरनेट का बिल,سيم,باقة النت,الانترنت,فاتورة النت,فاتورة الموبايل
health|medicine,medicines,pharmacy,doctor,dentist,clinic,hospital,gym,gym membership,vitamins,protein,blood test,checkup,health,physio,dawai,dawa,davai,दवाई,दवा,डॉक्टर,जिम,अस्पताल,دواء,ادويه,صيدليه,دكتور,طبيب,مستشفى,مستشفي,عياده,جيم,النادي,dental,dentists,eye test,spectacles,contact lenses,physiotherapy,lab test,vaccination,dawaiyan,gym ki fees,doctor ki fees,दवाइयां,दवाओं,जिम की फीस,डॉक्टर की फीस,डेंटिस्ट,टेस्ट,دوا,الدوا,ادويه,الادويه,دكتور الاسنان,اسنان,تحاليل,علاج,الصيدليه,فيتامينات
travel|flight,flights,flight ticket,flight tickets,hotel,visa,travel,trip,air ticket,plane ticket,hotel booking,holiday,फ्लाइट,होटल,टिकट,طيران,تذكرة طيران,تذكره,فندق,فيزا,السفر,سفر,airbnb,visa fees,luggage,air tickets,train ticket,train tickets,bus tickets,tour,resort,staycation,हवाई टिकट,ट्रेन टिकट,वीज़ा,यात्रा,घूमने,تذاكر طيران,تذاكر السفر,الفندق,الطيران,شاليه
education|school fees,school fee,tuition,course,books,book,class fees,tuition fees,exam fee,education,kitab,किताबें,किताब,स्कूल फीस,स्कूल की फीस,ट्यूशन,رسوم المدرسه,كتب,كتاب,دوره,المدرسه,دروس,textbooks,notebooks,college fees,coaching fees,stationery for school,kids fees,bachchon ki fees,fees,school,class,classes,swimming class,piano lessons,फीस,बच्चों की फीस,कॉलेज की फीस,कोचिंग,कॉपी,قرطاسيه,رسوم,رسوم الجامعه,اقساط المدرسه,الجامعه,كورس
fixed_expenses|rent,house rent,insurance,maid,car loan,emi,home loan,society maintenance,maintenance,nanny,driver salary,kiraya,car insurance,car emi,किराया,मेड,ईएमआई,इंश्योरेंस,ايجار,الايجار,تامين,خادمه,قسط السياره,القسط,قسط,flat rent,apartment rent,villa rent,maid salary,housing loan,loan installment,car installment,ghar ka kiraya,makaan ka kiraya,flat ka kiraya,gaadi ki emi,घर का किराया,मकान का किराया,गाड़ी की ईएमआई,लोन,ایجار البيت,ايجار البيت,ايجار الشقه,راتب الخادمه,راتب السايق,قرض السياره
other|haircut,laundry,salon,barber,charity,zakat,donation,tip,courier,dry cleaning,stationery,pet food,repair,plumber,नाई,बाल कटवाने,हेयरकट,حلاق,حلاقه,صالون,صدقه,غسيل,مغسله
"""
CATEGORY_NAMES = {  # words that name a whole category in a question / budget
 'groceries':'groceries','grocery':'groceries','food':'dining','dining':'dining','dining out':'dining','eating out':'dining','restaurants':'dining','transport':'transport','shopping':'shopping','entertainment':'entertainment','utilities':'utilities','health':'health','travel':'travel','education':'education','fuel':'transport','petrol':'transport','telecom':'telecom','health care':'health','medical':'health','bills':'utilities','holidays':'travel','fun':'entertainment','clothing':'shopping','ग्रॉसरी':'groceries','ग्रोसरी':'groceries','खाने पीने':'dining','डाइनिंग':'dining','रेस्टोरेंट':'dining','ट्रांसपोर्ट':'transport','शॉपिंग':'shopping','एंटरटेनमेंट':'entertainment','मनोरंजन':'entertainment','यूटिलिटी':'utilities','यूटिलिटीज':'utilities','हेल्थ':'health','ट्रैवल':'travel','ट्रेवल':'travel','एजुकेशन':'education','पढ़ाई':'education','البقاله':'groceries','المطاعم':'dining','الاكل':'dining','المواصلات':'transport','التنقل':'transport','التسوق':'shopping','الترفيه':'entertainment','الصحه':'health','السفر':'travel','التعليم':'education','الاتصالات':'telecom','الخدمات':'utilities','الفواتير':'utilities'}

# ---- currencies
CUR = {
 'AED':"aed dhs dh dirham dirhams derham derhams durham durhams dirhum dirhams dhiram dhirams dirhem dirhems diram dirams daram darams bucks दिरहम दरहम درهم دراهم درهما".split()+['a e d','ae d','a ed'],
 'INR':"inr rs rupee rupees rupaye rupay rupiye rupiya rupya rupaya rupe rupees ruppees rupay rupiah रुपये रुपए रुपया रुपय रूपए रूपये روبيه روبيات روبية".split(),
 'USD':"usd dollar dollars डॉलर دولار دولارات".split()+['us dollars','us dollar'],
 'EUR':"eur euro euros यूरो يورو".split(),
 'GBP':"gbp pound pounds quid sterling पाउंड باوند".split(),
 'SAR':"sar riyal riyals saudi riyals रियाल ريال ريالات".split(),
}
CUR.update({'PKR':['pakistani rupees','pakistani rupee','pkr'],'PHP':['pesos','peso','philippine pesos','php'],'ZAR':['rand','zar'],'EGP':['egyptian pounds','جنيه','جنيه مصري'],'QAR':['qatari riyals','qatari riyal'],'OMR':['omani rials','omani riyals'],'KES':['kenyan shillings','shillings'],'NGN':['naira'],'BDT':['taka'],'LKR':['sri lankan rupees'],'THB':['baht']})
CUR['SAR']=[x for x in CUR['SAR'] if x!='saudi']+['saudi riyals','ريال سعودي']
# only straight after a number (what recognisers write for "AED"/"dirhams")
CUR_AFTER_NUM = ['a ed','a d','aid','ad','aad','aedt','a edt','aeb','a eb','ed','e d','oed','a dt','edt','ah ed','a a d','a e the','a e b','a i d','aide','ae','d','their arms','there arms','the arms','de rums','the rums','der hams','dir hams','dear hams','dear ham','drums','durans','durand','derams','darhams','dirhans','they rams','the rams','dhs only','a ed only','ay ee dee','ay e d','a e t','am ed','eighty d']

# ---- banks / card words
BANKS = {  # canonical issuer key -> spoken forms
 'Mashreq':['mashreq','mashrek','mash rek','mash wreck','mushrik','mashriq','mashrik','mush wreck','neo','मशरेक','मशरिक','मश्रेक','المشرق','مشرق'],
 'ADCB':['adcb','a d c b','ad cb','adc b','a dcb','abu dhabi commercial','एडीसीबी','एडीसीबीआई','ए डी सी बी','एड सीबी','ادسيبي','اي دي سي بي','ادسب','اي دي سي بي','ابوظبي التجاري','اي دي سي بي'],
 'Emirates NBD':['emirates nbd','enbd','e nbd','e n b d','n b d','nbd','emirates n b d','ईएनबीडी','एनबीडी','ई एन बी डी','एमिरेट्स एनबीडी','الامارات الوطني','اي ان بي دي','ان بي دي','انبيدي','الامارات دبي الوطني','الامارات دبي','اي ان بي دي'],
 'HDFC':['hdfc','h d f c','hd fc','hdf c','एचडीएफसी','एच डी एफ सी','اتش دي اف سي'],
 'SBI':['sbi','s b i','state bank','एसबीआई','एस बी आई','اس بي اي'],
 'Wio':['wio','we oh','weo','vio','w i o','वियो','विओ','वीओ','विवो','वायो','وايو','ويو','wiyo','wee oh'],
 'ICICI':['icici','i c i c i','आईसीआईसीआई'],'Axis':['axis','axis bank'],'Kotak':['kotak','कोटक'],
 'FAB':['fab','f a b','first abu dhabi','ابوظبي الاول'],'ADIB':['adib','a d i b'],'DIB':['dib','d i b','dubai islamic'],
 'Emirates Islamic':['emirates islamic'],'RAKBANK':['rakbank','rak bank','rak'],'HSBC':['hsbc','h s b c'],'CBD':['cbd','c b d'],
 'Liv':['liv'],'Citi':['citi','citibank','city bank'],'SIB':['sib','sharjah islamic'],'Standard Chartered':['standard chartered'],'Amex':['amex','american express'],
}
CARD_PRODUCTS = {'cashback':['cashback','cash back','कैशबैक','كاش باك','كاشباك'],'365':['365','three sixty five','three six five','تلاتميه وخمسه وستين'],
 'noon one':['noon one','noon 1','noon','नून','نون'],'regalia':['regalia','regaliya','रेगलिया','ريجاليا'],'platinum':['platinum'],'titanium':['titanium'],'infinite':['infinite'],'traveller':['traveller','traveler'],
 'millennia':['millennia','millenia'],'rewards':['rewards'],'solitaire':['solitaire'],'gold':['gold'],'skywards':['skywards'],'touchpoints':['touchpoints','touch points'],'simplycash':['simply cash'],'amazon':['amazon pay']}
CARD_WORDS = ['card','cards','credit card','debit card','kard','कार्ड','क्रेडिट कार्ड','بطاقه','البطاقه','بطاقة','كرت','الكرت','بطاقتي','كارت','بطاقات','بطاقاتي']
CASH = ['cash','naqad','nakad','कैश','नकद','कैश में','نقدا','الكاش','كاش','نقد','نقدي']
ACC_PRODUCTS = {'current':['current','current account','करंट','करंट अकाउंट','جاري','الجاري'],'savings':['savings','saving','savings account','saving account','सेविंग्स','सेविंग','बचत','बचत खाता','توفير','التوفير','الادخار'],
 'nre':['nre','n r e','nre account','एनआरई','ان ار اي'],'nro':['nro','n r o'],'salary account':['salary account']}
ACC_WORDS = ['account','accounts','acount','खाता','खाते','अकाउंट','khata','khate','حساب','حسابي','الحساب','bank']

# ---- day words -> days ago
DAYS = {'innale':1,'kahapon':1,'kanina':0,'jana':1,'today':0,'todays':0,'yesterdays':1,'last nights':1,'earlier today':0,'tonight':0,'this morning':0,'this evening':0,'this afternoon':0,'just now':0,'aaj':0,'aj':0,'आज':0,'اليوم':0,'الليله':0,'الصبح':0,'الحين':0,'abhi':0,'अभी':0,
 'yesterday':1,'last night':1,'yday':1,'yester day':1,'kal':1,'kal raat':1,'कल':1,'कल रात':1,'امس':1,'البارحه':1,'مبارح':1,'امبارح':1,'day before yesterday':2,'the day before yesterday':2,'day before':2,'parso':2,'parson':2,'परसों':2,'परसो':2,'اول امس':2,'قبل امس':2,'اول امبارح':2}
WEEKDAYS = {'monday':0,'tuesday':1,'wednesday':2,'thursday':3,'friday':4,'saturday':5,'sunday':6,
 'somvaar':0,'somvar':0,'mangalvaar':1,'mangalwar':1,'budhvaar':2,'budhwar':2,'guruvaar':3,'guruwar':3,'shukravaar':4,'shukrawar':4,'shanivaar':5,'shaniwar':5,'ravivaar':6,'raviwar':6,'itvaar':6,'itwar':6,
 'सोमवार':0,'मंगलवार':1,'बुधवार':2,'गुरुवार':3,'शुक्रवार':4,'शनिवार':5,'रविवार':6,'इतवार':6,
 'الاثنين':0,'الاتنين':0,'الثلاثاء':1,'التلات':1,'الثلاثا':1,'الاربعاء':2,'الاربعا':2,'الخميس':3,'الجمعه':4,'السبت':5,'الاحد':6}
MONTHS = {'january':1,'february':2,'march':3,'april':4,'may':5,'june':6,'july':7,'august':8,'september':9,'october':10,'november':11,'december':12,'jan':1,'feb':2,'mar':3,'apr':4,'jun':6,'jul':7,'aug':8,'sep':9,'sept':9,'oct':10,'nov':11,'dec':12,
 'जनवरी':1,'फरवरी':2,'मार्च':3,'अप्रैल':4,'मई':5,'जून':6,'जुलाई':7,'अगस्त':8,'सितंबर':9,'अक्टूबर':10,'नवंबर':11,'दिसंबर':12,'يناير':1,'فبراير':2,'مارس':3,'ابريل':4,'مايو':5,'يونيو':6,'يوليو':7,'اغسطس':8,'سبتمبر':9,'اكتوبر':10,'نوفمبر':11,'ديسمبر':12}
AGO = {'day':1,'days':1,'week':7,'weeks':7,'din':1,'दिन':1,'hafte':7,'hafta':7,'हफ्ते':7,'हफ्ता':7,'ايام':1,'يوم':1,'يومين':1,'اسبوع':7,'اسابيع':7}
AGO_WORDS = ['ago','back','before','pehle','pahle','पहले']   # after the unit; Arabic "قبل" before it
# ---- periods (questions)
PERIODS = {'this month':'this_month','the month':'this_month','month so far':'this_month','is mahine':'this_month','iss mahine':'this_month','is month':'this_month','iss month':'this_month','इस महीने':'this_month','هذا الشهر':'this_month','هالشهر':'this_month','الشهر هذا':'this_month','هذا الشهر':'this_month','الشهر':'this_month',
 'last month':'last_month','previous month':'last_month','pichle mahine':'last_month','pichhle mahine':'last_month','last mahine':'last_month','पिछले महीने':'last_month','الشهر الماضي':'last_month','الشهر اللي فات':'last_month','الشهر اللي طاف':'last_month','الشهر الفايت':'last_month',
 'this week':'this_week','is hafte':'this_week','iss hafte':'this_week','is week':'this_week','इस हफ्ते':'this_week','هذا الاسبوع':'this_week','هالاسبوع':'this_week','الاسبوع هذا':'this_week',
 'last week':'last_week','pichle hafte':'last_week','पिछले हफ्ते':'last_week','الاسبوع الماضي':'last_week','الاسبوع اللي فات':'last_week',
 'this year':'this_year','is saal':'this_year','iss saal':'this_year','इस साल':'this_year','هالسنه':'this_year','هذه السنه':'this_year','هذا العام':'this_year','السنه هذي':'this_year','last year':'last_year','pichle saal':'last_year','पिछले साल':'last_year','السنه الماضيه':'last_year',
 'today':'today','aaj':'today','आज':'today','اليوم':'today','yesterday':'yesterday','kal':'yesterday','कल':'yesterday','امس':'yesterday','this weekend':'this_weekend','last weekend':'last_weekend','next month':'next_month','next week':'next_week','last 30 days':'last_30_days','last 7 days':'last_7_days'}
# ---- screens
SCREENS = {'home':['home','home screen','dashboard','main screen','main page','होम','الرئيسيه','الصفحه الرئيسيه'],
 'budget':['budget','budgets','my budget','budget page','बजट','الميزانيه','ميزانيتي','ميزانيه'],
 'categories':['categories','category list','कैटेगरी','الفئات'],'rules':['rules','my rules','القواعد'],
 'activity':['activity','transactions','payments','transaction list','history','my transactions','all payments','transaction history','spending list','ट्रांजैक्शन','लेनदेन','एक्टिविटी','المعاملات','العمليات','النشاط','عملياتي'],
 'review':['review'],'cards':['cards','my cards','card list','credit cards','wallet','कार्ड','कार्ड्स','بطاقاتي','البطاقات'],
 'best_cards':['best cards','best card list','top cards','card ranking','افضل البطاقات'],'which_card':['which card'],
 'splits':['splits','split','split bills','shared expenses','स्प्लिट','स्प्लिट्स','التقسيم','القسمه','التقسيمات'],
 'wealth':['wealth','net worth','assets','investments','portfolio','वेल्थ','संपत्ति','الثروه','ثروتي','الاصول'],
 'goals':['goals','my goals','savings goals','saving goals','गोल्स','लक्ष्य','الاهداف','اهدافي'],
 'subscriptions':['subscriptions','my subscriptions','subs','recurring payments','सब्सक्रिप्शन','सब्सक्रिप्शंस','الاشتراكات','اشتراكاتي'],
 'reports':['reports','report','monthly report','charts','analytics','insights','रिपोर्ट','रिपोर्ट्स','التقارير','تقرير','التقرير'],
 'remittances':['remittances','remittance'],'statements':['statements','statement','card statements','bank statements','स्टेटमेंट','स्टेटमेंट्स','كشف الحساب','كشوفات','الكشوفات'],
 'household':['household'],'family':['family','family page'],'vault':['vault','the vault','documents'],'connections':['connections','connected accounts','linked emails'],
 'backup':['backup','backups'],'sync':['sync'],'privacy':['privacy','privacy settings'],'ai':['ai','ai settings'],'plus':['plus','pro','pulse pro'],
 'settings':['settings','setting','app settings','preferences','सेटिंग','सेटिंग्स','الاعدادات','اعدادات']}

# ---- numbers
EN = {'zero':0,'one':1,'two':2,'three':3,'four':4,'five':5,'six':6,'seven':7,'eight':8,'nine':9,'ten':10,'eleven':11,'twelve':12,'thirteen':13,'fourteen':14,'fifteen':15,'sixteen':16,'seventeen':17,'eighteen':18,'nineteen':19,
 'twenty':20,'thirty':30,'forty':40,'fourty':40,'fifty':50,'sixty':60,'seventy':70,'eighty':80,'ninety':90,'twendy':20,'twenny':20,'thirdy':30,'therty':30,'fordy':40,'fifti':50,'sixdy':60,'sevendy':70,'eighdy':80,'ninedy':90,'tenner':10,'fiver':5}
HI_LIST = [  # 1..99: latin spellings ; devanagari
 "ek;एक","do;दो","teen,tin;तीन","chaar,char;चार","paanch,panch,paach,panj;पांच,पाँच","chhe,che,chhah,cheh,chhai;छह,छः,छे","saat;सात","aath,aat,aadh;आठ","nau;नौ","das,dus;दस",
 "gyarah,gyaarah,gyara;ग्यारह","barah,baarah,bara,baara;बारह","terah,tera;तेरह","chaudah,chauda,choda;चौदह","pandrah,pandra,pandhra;पंद्रह,पन्द्रह","solah,sola;सोलह","satrah,satra;सत्रह","atharah,athara,attharah;अठारह","unnis,unees,unnees;उन्नीस","bees,bis;बीस",
 "ikkis,ikkees,ikees;इक्कीस","bais,baees,bayees;बाईस,बाइस","teis,teyis,tayees;तेईस,तेइस","chaubis,chaubees,chobis;चौबीस","pachis,pacchis,pachees,pachchis,pachchees;पच्चीस","chhabbis,chabbis,chabbees;छब्बीस","sattais,satais;सत्ताईस,सत्ताइस","atthais,athais,atthaees;अट्ठाईस,अठ्ठाइस","untis,unattis,untees;उनतीस","tees,tis;तीस",
 "iktis,ikattis,iktees;इकतीस,इकत्तीस","battis,battees;बत्तीस","taintis,tetis,taintees;तैंतीस,तेतीस","chautis,chauntis,chautees;चौंतीस,चौतीस","paintis,paintees;पैंतीस","chhattis,chattis;छत्तीस","saintis,saintees;सैंतीस","adtis,artis;अड़तीस","untalis,untaalis;उनतालीस","chalis,chaalis,chalees,challis;चालीस",
 "iktalis,iktaalis;इकतालीस","bayalis,byalis;बयालीस","taintalis,taitalis;तैंतालीस","chauvalis,chavalis,chauralis,chawalis;चौवालीस,चवालीस","paintalis,paitalis;पैंतालीस","chhiyalis,chiyalis;छियालीस","saintalis;सैंतालीस","adtalis,artalis;अड़तालीस","unchas,unanchas;उनचास","pachas,pachaas,pachhas,pachass;पचास",
 "ikyavan,ikyawan;इक्यावन","bavan,bawan;बावन","tirpan,trepan;तिरपन","chauvan,chauwan;चौवन","pachpan;पचपन","chhappan,chappan;छप्पन","sattavan,sattawan;सत्तावन","atthavan,atthawan;अट्ठावन","unsath;उनसठ","saath,sath;साठ",
 "iksath;इकसठ","basath;बासठ","tirsath,tresath;तिरसठ","chausath;चौंसठ","painsath,paisath;पैंसठ","chhiyasath,chiyasath;छियासठ","sadsath,sarsath;सड़सठ","adsath,arsath;अड़सठ","unhattar;उनहत्तर","sattar,sattur;सत्तर",
 "ikhattar;इकहत्तर","bahattar;बहत्तर","tihattar;तिहत्तर","chauhattar;चौहत्तर","pachattar,pachhattar,pichattar,pachhatar;पचहत्तर,पिचहत्तर","chhihattar,chihattar;छिहत्तर","satattar,sathattar;सतहत्तर","athhattar,athattar;अठहत्तर","unasi,unnasi;उन्यासी","assi,asi,ussi;अस्सी",
 "ikyasi;इक्यासी","bayasi;बयासी","tirasi;तिरासी","chaurasi;चौरासी","pachasi,pichasi;पचासी","chhiyasi,chiyasi;छियासी","sattasi;सत्तासी","atthasi,athasi;अट्ठासी,अठासी","navasi;नवासी","nabbe,nabbay,nubbe,nabe;नब्बे",
 "ikyanve;इक्यानवे","banve;बानवे","tiranve;तिरानवे","chauranve;चौरानवे","pachanve,panchanve;पचानवे,पंचानवे","chhiyanve;छियानवे","sattanve;सत्तानवे","atthanve;अट्ठानवे","ninyanve,ninanve,ninyanave;निन्यानवे,निन्यानबे"]
MULT = {'hundred':100,'hundreds':100,'thousand':1000,'thousands':1000,'grand':1000,'k':1000,'lakh':100000,'lakhs':100000,'lac':100000,'lacs':100000,'crore':10000000,'crores':10000000,'million':1000000,
 'sau':100,'sao':100,'hazaar':1000,'hazar':1000,'hajar':1000,'hajaar':1000,'hazzar':1000,'karod':10000000,'सौ':100,'हजार':1000,'हज़ार':1000,'लाख':100000,'करोड़':10000000,'हंड्रेड':100,'थाउजेंड':1000}
HI_FRAC = {'dhai':2.5,'dhaai':2.5,'adhai':2.5,'ढाई':2.5,'dedh':1.5,'ded':1.5,'डेढ़':1.5,'डेढ':1.5}
HI_MOD = {'saade':.5,'sade':.5,'saadey':.5,'sarhe':.5,'saarhe':.5,'sava':.25,'sawa':.25,'savaa':.25,'सवा':.25,'sadhe':.5,'saadhe':.5,'साढ़े':.5,'साढे':.5,'paune':-.25,'pone':-.25,'पौने':-.25}
HI_EN = {'फिफ्टी':50,'ट्वेंटी':20,'थर्टी':30,'फोर्टी':40,'हंड्रेड':100}
AR = {'اثني':2,'اثنا':2,'اتني':2,'واحد':1,'اثنين':2,'اثنان':2,'ثنين':2,'اتنين':2,'ثلاثه':3,'ثلاث':3,'تلاته':3,'تلات':3,'اربعه':4,'اربع':4,'خمسه':5,'خمس':5,'سته':6,'ست':6,'سبعه':7,'سبع':7,'ثمانيه':8,'ثمان':8,'ثماني':8,'تمانيه':8,'تمن':8,'تسعه':9,'تسع':9,'عشره':10,'عشر':10,
 'احدعشر':11,'حداشر':11,'احدعش':11,'دعش':11,'اثناعشر':12,'اثنعش':12,'اطنعش':12,'اتناشر':12,'ثلاثطعش':13,'ثلطعش':13,'تلتاشر':13,'اربعطعش':14,'اربعتاشر':14,'خمسطعش':15,'خمستعش':15,'خمستاشر':15,'ستطعش':16,'ستعش':16,'ستاشر':16,'سبعطعش':17,'سبعتاشر':17,'ثمنطعش':18,'ثمانطعش':18,'تمنتاشر':18,'تسعطعش':19,'تسعتاشر':19,
 'عشرين':20,'عشرون':20,'ثلاثين':30,'ثلاثون':30,'تلاتين':30,'اربعين':40,'اربعون':40,'خمسين':50,'خمسون':50,'ستين':60,'ستون':60,'سبعين':70,'سبعون':70,'ثمانين':80,'ثمانون':80,'تمانين':80,'تسعين':90,'تسعون':90}
AR_HUND = {'ميه':100,'مايه':100,'ميتين':200,'مايتين':200,'مايتان':200,'ثلاثميه':300,'تلتميه':300,'ثلثميه':300,'ثلاثمايه':300,'تلاتميه':300,'اربعميه':400,'ربعميه':400,'اربعمايه':400,'خمسميه':500,'خمسمايه':500,'ستميه':600,'ستمايه':600,'سبعميه':700,'سبعمايه':700,'ثمانميه':800,'ثمنميه':800,'تمنميه':800,'ثمانمايه':800,'تسعميه':900,'تسعمايه':900}
AR_THOU = {'الف':1000,'الاف':1000,'الفين':2000}
AR_FRAC = {'نص':.5,'نصف':.5,'ربع':.25}
# names a person may have in Hindi / Arabic letters are matched by consonant skeleton (see nlu.skeleton)
LETTER_NAMES = {'ay':'a','bee':'b','be':'b','see':'c','cee':'c','dee':'d','ee':'e','eff':'f','gee':'g','jay':'j','kay':'k','kei':'k','ke':'k','k':'k','em':'m','en':'n','pee':'p','pea':'p','pe':'p','pi':'p','p':'p','ar':'r','are':'r','es':'s','tee':'t','tea':'t','vee':'v','के':'k','पी':'p','كي':'k','بي':'b','j':'j','d':'d','s':'s','r':'r','a':'a','m':'m','b':'b','n':'n','t':'t','g':'g','v':'v','c':'c','e':'e','f':'f','h':'h','l':'l','el':'l'}

for _d, _w in enumerate(('mondays somvar somvaar somwar सोमवार', 'tuesdays mangalvar mangalvaar mangalwar mangal मंगलवार', 'wednesdays budhvar budhvaar budhwar बुधवार', 'thursdays guruvar guruvaar guruwar veervar jumerat गुरुवार वीरवार', 'fridays shukravar shukravaar shukrawar shukrvar jumma jumme juma शुक्रवार', 'saturdays shanivar shanivaar shaniwar शनिवार', 'sundays ravivar ravivaar raviwar itwar itvaar itwaar रविवार इतवार')):
    for _x in _w.split(): WEEKDAYS.setdefault(_x, _d)
AR.update({'احد': 1, 'ثلاثهعشر': 13, 'ثلاثتعشر': 13, 'ثلتطعشر': 13, 'ثلاثطعشر': 13, 'اربعطعشر': 14, 'اربعتعشر': 14, 'خمسطعشر': 15, 'خمستعشر': 15, 'ستطعشر': 16, 'ستعشر': 16, 'سبعطعشر': 17, 'سبعتعشر': 17, 'ثمنطعشر': 18, 'ثمانطعشر': 18, 'ثمنتعشر': 18, 'ثمانتعشر': 18, 'تسعطعشر': 19, 'تسعتعشر': 19})
from more_words import SHOPS_MORE, THINGS_MORE
THINGS_RAW = THINGS_RAW.strip() + '\n' + THINGS_MORE.strip()
_have = {l.split('|')[0].lower() for l in SHOPS_RAW.strip().splitlines()}
SHOPS_RAW = SHOPS_RAW.strip() + '\n' + '\n'.join(l for l in SHOPS_MORE.strip().splitlines() if l.split('|')[0].lower() not in _have)
import sys, round4_words, round5_words, round6_words, round7_words
round4_words.add(sys.modules[__name__])
round5_words.add(sys.modules[__name__])
round6_words.add(sys.modules[__name__])
round7_words.add(sys.modules[__name__])
