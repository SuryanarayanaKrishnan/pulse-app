# -*- coding: utf-8 -*-
"""Words added after the fifth blind round: Egyptian and Levantine days,
everyday things in Hindi and Arabic, more first names."""
PERIODS = dict(today='النهارده|انهارده|النهاردا|الليله', yesterday='مبارح|امبارح|البارح|البارحه', this_month='الشهر ده|هادا الشهر|الشهر الحالي', this_week='الاسبوع ده|هالجمعه', this_year='السنه دي|هالعام', last_month='الشهر اللي قبله|الشهر الفائت', last_week='الجمعه اللي فاتت')
DAYS = {0: 'النهارده|انهارده|النهاردا', 1: 'مبارح|امبارح|البارح|البارحه', 2: 'اول مبارح|اول امبارح|اول امس|قبل امس'}
THINGS = """utilities|current bill,current ka bill,light bill,light ka bill,करंट बिल,करंट का बिल,कहरबा,الكهربا والماي,سلندر,سلندر الغاز,انبوبه,انبوبه الغاز
health|dawakhana,dawakhane,dawa khana,दवाखाना,दवाखाने,النادي الرياضي,كشف,الكشف,كشفيه,فيتامينات,تحاليل,علاج,العلاج,جلسه علاج
dining|momo,momos,मोमो,मोमोज,मोमोस,मेस,मेस का बिल,mess bill,منقوشه,مناقيش,كنافه,مشاوي,بلاليط,كشري,طعميه,فلافل,كرواسون,ايس كريم,ايسكريم,عصير,بيتزا,برجر
shopping|स्विच,तार,बल्ब,switch,extension cord,chudiyan,choodiyan,chudi,chooriyan,चूड़ियां,चूड़ियाँ,बैंगल,عبايه,جزمه,نعال,بنطلون,قميص,فستان,عطر,ستاير,غلايه,سماعه,ساعه يد
entertainment|الملاهي,ملاهي,الالعاب,حديقه الحيوان,بولينج,padel court,padel,paddle court,football pitch,futsal
transport|التكسي,تكسي,التاكسي,تاكسي,تاكسيه,شوفير,بنزين,باركن,باركينج,تواير,فرامل,gaadi dhulwai,gaari dhulwai,dhulwai,धुलवाई,गाड़ी धुलवाई"""
FIRST = '''saif saeed sunil anil sunita ravi rami ramy tarek tariq hassan hussain hussein mariam maryam layla laila nour noor hind mona huda yasmin yasmine dina rana reem salma khadija amna abdullah abdulla ibrahim ismail ali hamad hamdan mansour majid nasser sultan zayed
suresh ramesh mahesh ganesh dinesh rajesh mukesh kiran manish nitin sachin vijay ajay sanjay arjun karan varun akash gaurav pankaj deepa kavya swati shruti divya nisha ritu
रवि सुनील अनिल सुरेश रमेश महेश राजेश मुकेश मनीष नितिन सचिन विजय अजय संजय अर्जुन करण वरुण आकाश गौरव दिव्या निशा सैफ सईद हसन
رامي سيف سعيد حسن حسين مريم ليلى نوره نوف هند منى هدى دينا رنا ريم سلمى عبدالله ابراهيم اسماعيل حمد حمدان منصور ماجد ناصر طارق زياد وليد هاني سمير ياسر'''.split()
def add(L):
    for k, v in PERIODS.items():
        for w in v.split('|'): L.PERIODS.setdefault(w, k)
    for d, v in DAYS.items():
        for w in v.split('|'): L.DAYS.setdefault(w, d)
    L.THINGS_RAW += '\n' + THINGS
