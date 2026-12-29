# -*- coding: utf-8 -*-
"""Cue words: one idea said in English, Hinglish, Hindi and Arabic shares one
cue, so what the net learns from one language helps the others. A cue is only
evidence for the net; it never decides on its own."""

CUES = {
 # --- asking
 'q': """how much|how many|how|what|whats|what is|when|which|where|who|why|did i|do i|does|am i|have i|is my|is it|are my|is there|any idea
  kitna|kitne|kitni|kya|kab|kaun|kaunsa|kaunsi|konsa|konsi|kon sa|kahan|kaha|kaise|kaisa|kyun|कितना|कितने|कितनी|क्या|कब|कौन|कौनसा|कौन सा|कौन सी|कहां|कहाँ|कैसा|कैसे|क्यों
  كم|شو|ايش|وش|شنو|ماذا|ما هو|ما هي|متى|متي|اي|اني|اي واحد|وين|اين|مين|منو|هل|قديش|كيف|ليش|شقد|شكثر""",
 'howmuch': "how much|how many|kitna|kitne|kitni|कितना|कितने|कितनी|كم|قديش|شكثر|شقد",
 'when': "when|kab|कब|متى|متي|what day|what date|kis din|due date|last date|किस दिन|اي يوم|موعد|تاريخ",
 'which': "which|kaunsa|konsa|kaunsi|konsi|kaun sa|kon sa|कौनसा|कौन सा|कौन सी|اي بطاقه|اي|اني",
 'tell': "tell me|show me|give me|let me know|let me see|i want to know|can you tell|check|find|batao|bata|bataiye|bata do|dikhao|dikha|dikhado|बताओ|बताइए|बता|दिखाओ|दिखा|दिखाइए|قولي|قول لي|خبرني|خبريني|عطني|اعطني|ورني|وريني|ارني|علمني|شوف|ابي اعرف|ابغى اعرف|اريد اعرف",
 # --- money out
 'spent': """spent|paid|bought|purchased|ordered|gave|cost|costed|cost me|dropped|blew|shelled out|coughed up|forked out|picked up|grabbed|had|charged|swiped|tapped|filled|topped up|recharged|splurged|got charged|set me back|damage was|ran me|burned|burnt|went on|booked|renewed
  kharch|kharcha|kharch kiya|kharch kiye|kharch hua|kharch hue|diya|diye|de diye|de diya|di|kharida|kharide|kharidi|liya|liye|li|lage|laga|lag gaye|lag gaya|udaye|uda diye|bhara|bhare|bharwaya|mangwaya|mangaya|pay kiya|pay kiye|paid kiya|khaya|chala gaya|chale gaye|nikal gaye|kat gaye|kata|karwaya|karaya
  खर्च|खर्चा|खर्च किया|खर्च किए|खर्च हुए|दिया|दिए|दिये|दे दिए|दी|खरीदा|खरीदे|खरीदी|लिया|लिए|ली|लगे|लगा|लग गए|उड़ाए|भरा|भरे|भरवाया|मंगवाया|मंगाया|पे किया|पे किए|चुकाए|कट गए|चले गए|खाया|करवाया
  صرفت|دفعت|دفعنا|اشتريت|شريت|شرينا|خذت|اخذت|خديت|كلفني|كلفتني|كلف|طلبت|طلبنا|عبيت|حاسبت|راح|راحت|انخصم|خصم|خصموا|سحبت|سحبوا|صرفنا|تعشيت|تغديت|حجزت|شحنت|جددت|اكلت|مصروف""",
 'spendn': "spend|spending|expense|expenses|expenditure|kharch|kharcha|kharche|खर्च|खर्चा|खर्चे|مصاريف|مصروف|مصروفي|مصاريفي|المصاريف|صرفي|اصرف",
 'log': "log|record|note|note down|add|put|put down|enter|write down|jot down|save|register|likh|likho|likh lo|likh do|note kar|note karo|note kar lo|jod|jodo|add karo|add kar|daal|daal do|dal do|daalo|लिख|लिखो|लिख लो|लिख दो|नोट करो|नोट कर लो|जोड़|जोड़ो|डाल|डाल दो|डालो|ऐड करो|ऐड|سجل|سجلي|سجل لي|اكتب|اضف|ضيف|ضيفي|حط|دون|قيد",
 # --- money in
 'got': "received|recieved|got|credited|came in|came|earned|deposited|landed|hit my account|got paid|just got|coming in|aaya|aayi|aaye|aa gaya|aa gayi|aa gaye|aya|ayi|aye|mila|mile|mili|mil gaya|mil gaye|mil gayi|jama hua|credit hua|credit hui|आया|आई|आयी|आए|आये|आ गया|आ गई|आ गए|मिला|मिले|मिली|मिल गया|मिल गई|मिल गए|जमा हुआ|क्रेडिट|استلمت|وصلني|وصلتني|وصل|جاني|جتني|جاتني|نزل|نزلت|نزلي|دخل|دخلت|دخلي|حصلت|قبضت|اخذت راتبي|انودع|اودعوا",
 'incomen': "galla|bikri|takings|todays sales|बिक्री|गल्ला|salary|paycheck|pay cheque|wages|bonus|refund|refunded|cashback|cash back|commission|dividend|interest|reimbursement|reimbursed|freelance|freelancing|income|allowance|incentive|eidi|stipend|payout|tankhwah|tankha|tankhwa|pagaar|tanakhwah|kamai|कमाई|सैलरी|सेलरी|तनख्वाह|पगार|वेतन|बोनस|रिफंड|रिफ़ंड|कैशबैक|इनकम|راتب|الراتب|راتبي|معاش|المعاش|معاشي|بونص|بونس|مكافاه|استرداد|استرجاع|كاش باك|كاشباك|عموله|دخلي|دخل|عيديه|ارباح",
 # --- people paying back
 'back': "back|paid me back|paid back|gave back|returned|repaid|wapas|vapas|wapis|waapas|lauta|lautaya|lautaye|lautaa diye|chukaya|chuka diye|chuka diya|वापस|वापिस|लौटा|लौटाए|लौटाया|लौटा दिए|चुकाए|चुका दिए|चुका दिया|رجع|رجعلي|رجع لي|رجعت|ردلي|رد لي|رد|رديت|سددلي|سدد لي|سددني|عطاني|اعطاني|عطتني|رجعتلي|رجعت لي|رجعلي|ارجع|دينه|ديني",
 'me': "me|mujhe|mujhko|mereko|mere ko|muje|मुझे|मुझको|मेरे को|لي|الي|عطاني|حولي|حول لي|دفعلي|دفع لي|رجعلي|ردلي|سددلي|عطتني|اعطاني|ارسلي|رسلي|طرشلي",
 'i': "i|ive|i ve|we|maine|mene|maine|hamne|humne|मैंने|मैने|हमने|انا|احنا",
 'their': "his share|her share|their share|his part|her part|his half|her half|uska hissa|apna hissa|apna share|उसका हिस्सा|अपना हिस्सा|حصته|حصتها|نصيبه|نصيبها",
 'gaveto': "gave|sent|transferred to|handed|returned to|bheja|bheje|bhej diye|bhej diya|ko diye|ko diya|ko de diye|भेजे|भेजा|भेज दिए|को दिए|को दिया|को दे दिए|عطيت|اعطيت|حولت ل|ارسلت|رسلت|طرشت|رجعت ل|رديت ل|سددت ل|دفعت ل",
 'owe': "owe|owes|owed|owing|lend|lent|loan|borrowed|debt|udhaar|udhar|udhari|lene hain|lena hai|dene hain|dena hai|karz|उधार|उधारी|लेने हैं|लेना है|देने हैं|देना है|कर्ज|مديون|مديونين|يدين|دين|ديون|سلف|سلفت|سلفني|علي ل|عليه|عليها|لي عند|له عندي|يبيلي|يطلبني|اطلبه|اطلب",
 # --- between own accounts
 'move': "transfer|transferred|move|moved|moving|shift|shifted|send|sent|top up|put|bhejo|bhej|bhej do|bheja|daalo|daal do|dal do|daal diye|transfer kiya|transfer kiye|transfer karo|transfer kar do|shift karo|move karo|ट्रांसफर|ट्रांसफ़र|भेजो|भेज|भेजे|भेज दो|भेज दिए|डालो|डाल दो|डाल दिए|शिफ्ट|حول|حولت|حولي|تحويل|انقل|نقلت|نقل|احول|ودي|وديت|حطيت|حط",
 'from': "from|out of|se|से|من",
 'to': "to|into|in|onto|mein|me|main|ko|में|को|الى|الي|ل|لحساب|في",
 # --- card bills
 'bill': "bill|bills|statement|outstanding|dues|due|balance|credit card payment|minimum due|total due|full amount|बिल|बकाया|bakaya|स्टेटमेंट|فاتوره|فاتورة|الفاتوره|فواتير|مستحق|مستحقات|المستحق|رصيد البطاقه|كشف",
 'payoff': "cleared|clear|settled|paid off|pay off|paid|made a payment|payment|bhar diya|bhar diye|bhara|bhar di|chuka diya|chuka diye|chukaya|jama kiya|jama kar diya|clear kar diya|भर दिया|भरा|चुका दिया|चुकाया|जमा किया|जमा कर दिया|क्लियर|سددت|سديت|دفعت|خلصت|سداد|تسديد",
 'full': "in full|full|fully|entire|whole|complete|completely|pura|poora|puri|पूरा|पूरी|كامل|كامله|بالكامل|كله|كلها",
 # --- the last payment
 'split': "half half|halves|fifty fifty|half each|chipping in|chip in|go halves|baant do|बांट दो|बाँट दो|बांटो|baant lo|aadha aadha|आधा आधा|will pay half|pay half|to cover half|cover half|نص عليها|نصها عليها|بالنص|قسمها|قسموها|baantna|baantna hai|bantna|baat lo|बांटना|बाँटना|बांटने|बाँटने|बांटा|बाँटा|واقسمها|وقسمها|وتقاسمناها|تقاسمناها|وتقاسمنا|وقسمناها|قسمناها|split|splitting|share|shared|sharing|divide|divided|halves|half|half half|fifty fifty|50 50|go dutch|dutch|equally|baant|baanto|baant do|bant do|aadha|aadha aadha|aadhe|barabar|split karo|split kar do|बांट|बाँट|बांटो|बांट दो|आधा|आधा आधा|आधे|बराबर|स्प्लिट|हिस्सा|قسم|اقسم|قسمها|قسمه|اقسمها|نقسم|نقسمها|قسمنا|قسمت|تقاسمنا|تقسيم|مقسوم|بالنص|نص نص|بالتساوي|مناصفه|شير",
 'with': "with|between|among|and me|ke saath|ke sath|saath|sath|aur mere|ke beech|के साथ|साथ|के बीच|और मेरे|مع|بين|وياي|ويا|وبين",
 'corr': "scratch that|make that one|actually|wasnt|isnt|wrong|incorrect|mistake|not|should be|should have been|was supposed|change|change it|make it|make that|instead|meant|i mean|i said|correct|correction|correct it|fix|fix it|edit|update|sorry|oops|galat|galti|nahi|nahin|nhi|badlo|badal|badal do|badal ke|sahi karo|sahi kar do|theek karo|thik karo|balki|matlab|sudharo|गलत|गलती|नहीं|नही|बदलो|बदल|बदल दो|सही करो|सही कर दो|ठीक करो|ठीक कर दो|बल्कि|मतलब|सुधारो|غلط|مو|مش|موب|مهو|ليس|عدل|عدلها|عدله|غير|غيرها|غيره|صحح|صححها|قصدي|اقصد|بدل|خليها|خليه|سويها|المفروض|تصحيح|اسف",
 'no': "no it is|no its|no|nope|nah|na|nahi|arre nahi|नहीं|नही|ना|لا|لا لا|كلا",
 'del': "bin it|bin that|clear am|clear that|get that out|uda do|uda de|उड़ा दो|delete|remove|undo|erase|scrap|scratch|discard|get rid|take off|take that off|take it out|drop|reverse|wipe|cancel that|cancel it|cancel the last|didnt happen|dont save|hatao|hata do|hata|hatado|mita do|mitao|mita|nikaal|nikal do|nikaalo|delete karo|delete kar do|undo karo|हटाओ|हटा दो|हटा|मिटा|मिटाओ|मिटा दो|निकालो|निकाल दो|डिलीट|डिलीट करो|अनडू|احذف|احذفها|احذفه|حذف|امسح|امسحها|امسحه|مسح|شيل|شيلها|شيله|الغي|الغ|الغيها|الغاء|تراجع|ارجع عن|رجع عن",
 'lastref': "last one|the last|last entry|last payment|last transaction|last expense|previous|previous one|that|this|it|that one|this one|what i just|just added|just logged|just said|just entered|latest|recent one|wo|woh|vo|voh|wahi|usko|use|isko|ise|pichla|pichli|pichhla|pichle wala|aakhri|akhri|last wala|abhi wala|jo abhi|वो|वह|वही|उसको|उसे|इसको|इसे|पिछला|पिछली|आखिरी|अभी वाला|जो अभी|लास्ट वाला|اخر|الاخير|الاخيره|اخر عمليه|اخر وحده|هذي|هذه|هاي|هذا|ذيك|هاذي|السابق|السابقه|اللي قبل|اللي توها|توني",
 # --- app
 'open': "open|go to|goto|take me|take me to|bring up|pull up|show|navigate|navigate to|switch to|launch|jump to|head to|kholo|khol|khol do|kholna|le chalo|le jao|dikhao|pe jao|par jao|खोलो|खोल|खोल दो|खोलिए|ले चलो|ले जाओ|दिखाओ|पर जाओ|افتح|افتحي|افتح لي|فتح|وديني|ودني|خذني|روح|روحي|انتقل|اعرض|طلع|طلع لي|ورني",
 'screenw': "screen|page|tab|section|menu|screen pe|स्क्रीन|पेज|टैब|صفحه|الصفحه|شاشه|الشاشه|قسم",
 'set': "set|create|make|start|new|add|raise|increase|lower|reduce|cap|limit|keep|setup|set up|fix|banao|bana|bana do|banado|rakho|rakh do|rakh|set karo|set kar do|lagao|laga do|shuru karo|naya|nayi|kar do|बनाओ|बना|बना दो|रखो|रख दो|सेट|सेट करो|सेट कर दो|लगाओ|लगा दो|शुरू करो|नया|नई|حط|حطي|سوي|سو|سويلي|خلي|خل|اضف|ضيف|انشئ|انشي|حدد|جديد|جديده|زيد|ارفع|نزل|ابدا|اعمل|اعملي",
 'budgetw': "budget|budgets|limit|cap|spending limit|monthly limit|बजट|लिमिट|ميزانيه|الميزانيه|ميزانية|حد|سقف|بادجت",
 'goalw': "goal|goals|target|saving for|save for|savings goal|save up|lakshya|bachana|bachane|bachat|गोल|लक्ष्य|बचाना|बचाने|बचत|هدف|اهداف|الهدف|اوفر|نوفر|ادخار|توفير|اجمع|تجميع",
 'catw': "category|categories|tag|label|file under|put under|categorise|categorize|classify|always|every time|whenever|rule|from now on|treat|कैटेगरी|कैटेगिरी|श्रेणी|हमेशा|रूल|نियम|hamesha|فئه|تصنيف|صنف|قاعده|دايم|دايما|كل مره|تحت",
 'subw': "subscription|subscriptions|subscribe|recurring|auto renew|autopay|renewal|renews|membership|सब्सक्रिप्शन|اشتراك|اشتراكات|اشتراكاتي|الاشتراكات|متكرر|تجديد",
 'rename': "rename|call it|name it|naam|naam badlo|नाम|नाम बदलो|سمي|سمه|سمها|غير اسم|اسم",
 'cancel': "let it be|forget i|leave am|leave that|never mind|nevermind|nvm|stop|cancel|forget it|forget about it|leave it|dont bother|skip it|abort|quit|exit|close|nothing|no thanks|rehne do|rehne de|rahne do|chhodo|chodo|chhod do|chod do|ruko|ruk jao|bas|band karo|kuch nahi|kuch nahin|jaane do|jane do|रहने दो|छोड़ो|छोड़ दो|रुको|रुक जाओ|बस|बंद करो|कुछ नहीं|जाने दो|كنسل|خلاص|انسى|انسي|انساها|وقف|توقف|ما عليه|ما عليك|بطلت|ولا شي|ولا شيء|مب لازم|خله|خليها على|الغ الامر|هونت",
 # --- not a payment that happened
 'future': "agle hafte|agle mahine|agla hafta|baad mein dena|dene hain|देने हैं|अगले हफ्ते|अगले महीने|will|ill|going to|gonna|have to|need to|needs to|must|should|shall|tomorrow|next week|next month|plan to|planning|want to|wanna|remind|reminder|remind me|dont forget|later|thinking of|supposed to|about to|due|by friday|dunga|doonga|dungi|karunga|karungi|karenge|lunga|lungi|kharidunga|jaunga|dena hai|deni hai|karna hai|karni hai|lena hai|kharidna|kharidna hai|bharna hai|bharni hai|yaad dilana|yaad dila|yaad dilao|chahiye|padega|padegi|aane wala|soch raha|soch rahi|दूंगा|दूंगी|करूंगा|करूंगी|करेंगे|लूंगा|लूंगी|देना है|देनी है|करना है|करनी है|लेना है|खरीदना|खरीदना है|भरना है|भरनी है|याद दिलाना|याद दिला|याद दिलाओ|चाहिए|पड़ेगा|पड़ेगी|सोच रहा|सोच रही|بكره|بكرا|باكر|غدا الجاي|لازم|راح ادفع|بدفع|بشتري|بحول|راح|ذكرني|ذكريني|لا تنسى|لا تنسي|ابغى|ابغي|ابي|ابا|اريد|ناوي|افكر|بعدين|الاسبوع الجاي|الشهر الجاي|سوف|ساشتري|سادفع",
 'cond': "if|maybe|perhaps|might|could|would|probably|suppose|wish|agar|shayad|kash|अगर|शायद|काश|لو|يمكن|اذا|ربما|ياريت",
 'neg': "dont let me|didnt|did not|havent|never|dont|do not|wasnt|not yet|nahi kiya|nahi diya|nahi liya|नहीं किया|नहीं दिया|नहीं लिया|ما دفعت|ما صرفت|ما اشتريت|ما شريت|لم|ما وصلني|لسه|لسا|بعدني",
 'other3': "he|she|they|my brother|my sister|my friend|my boss|my mom|my dad|my wife|my husband|the guy|people|someone|usne|unhone|bhai ne|dost ne|papa ne|mummy ne|उसने|उन्होंने|भाई ने|दोस्त ने|पापा ने|हو|هو|هي|هم|اخوي|اختي|صديقي|رفيجي|ابوي|امي",
 # --- question topics
 'afford': "stretch to|can i swing|could i swing|can we swing|can i manage|should i buy|should i get|should i|afford|can i buy|can i get|can i spend|enough for|enough to|le sakta|le sakti|kharid sakta|kharid sakti|kharch kar sakta|ले सकता|ले सकती|खरीद सकता|खरीद सकती|कर सकता|اقدر|اقدر اشتري|يمديني|فيني اشتري|يكفي|استطيع|ميزانيتي تسمح",
 'left': "left|remaining|remain|left over|how close|over budget|under budget|within|exceed|exceeded|on track|baki|baaki|bacha|bache|bachi|bacha hai|zyada|over|बाकी|बचा|बचे|बची|ज़्यादा|باقي|باقيلي|بقى|بقي|الباقي|المتبقي|تجاوزت|تعديت|زياده",
 'best': "best|better|most cashback|most points|which card|should i use|use for|sabse accha|sabse achha|behtar|zyada cashback|सबसे अच्छा|सबसे बढ़िया|बेहतर|افضل|احسن|استخدم|انسب",
 'worth': "net worth|worth|total assets|assets|wealth|how rich|net worth kitna|kul sampatti|नेट वर्थ|संपत्ति|कुल संपत्ति|ثروتي|الثروه|صافي|اصولي|املك|عندي كم|رصيدي|مجموع فلوسي",
 'recent': "recent|latest|last few|last five|last three|last ten|last transactions|last payments|haal ke|pichle paanch|pichle transactions|aakhri|हाल के|पिछले|पिछले पांच|आखिरी पांच|اخر عمليات|اخر خمس|اخر ثلاث|اخر مشتريات|اخر المعاملات|الاخيره|المعاملات",
 'total': "total|sum|average|altogether|overall|on average|compared|compare|more than|less than|most|biggest|highest|kul|kul milake|total kitna|sabse zyada|कुल|टोटल|सबसे ज्यादा|औसत|المجموع|مجموع|اجمالي|متوسط|اكثر|اكبر|اعلى|مقارنه",
 'please': "please|pls|kindly|can you|could you|hey pulse|pulse|zara|krna|plz|प्लीज|कृपया|ज़रा|जरा|من فضلك|لو سمحت|لو سمحتي|بليز|تكفى|ممكن",
 'time': "oclock|o clock|am|pm|minutes|minute|hours|hour|baje|बजे|minat|घंटे|मिनट|ghante|الساعه|ساعه|دقيقه|دقايق|ساعات",
 'measure': "km|kilometers|kilo|kg|degrees|percent|floor|gate|channel|number|room|flight|episode|chapter|page|terminal|goals|runs|overs|points|years old|people|steps|calories|किलो|डिग्री|मंजिल|नंबर|ओवर|रन|साल|كيلو|درجه|الدور|الطابق|بوابه|رقم|غرفه|هدف|سنه|سنوات",
}
import round5_words
round5_words.cues(CUES)
