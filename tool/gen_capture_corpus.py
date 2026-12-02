#!/usr/bin/env python3
"""Generates test/fixtures/capture/corpus.json, the labelled UAE bank-message
corpus the capture regression harness runs (test/capture/corpus_test.dart).

Provenance (field `src`):
  bank-page  wording quoted from a bank's own public SMS-banking page
  reported   wording reported by customers (public forum posts) and re-typed
  composed   wording composed to match the layout a bank is known to use; all
             personal data (card digits, merchants, balances) is made up
Every case is synthetic text: no real customer message is stored. Add real,
anonymised misses from the in-app bug report here as `reported`.

expect.outcome: log | ignore.   For log: dir, amt (minor units), cur, l4,
merchant (substring, case-insensitive; optional).
"""
import json, pathlib

C = []
def log(bank, sender, text, amt, cur="AED", d="debit", l4=None, m=None, src="composed", tag=""):
    e = {"outcome": "log", "dir": d, "amt": amt, "cur": cur}
    if l4: e["l4"] = l4
    if m: e["merchant"] = m
    C.append({"bank": bank, "sender": sender, "text": text, "expect": e, "src": src, "tag": tag})
def ign(bank, sender, text, why, src="composed"):
    C.append({"bank": bank, "sender": sender, "text": text, "expect": {"outcome": "ignore", "why": why}, "src": src, "tag": why})

# ---- Emirates NBD
log("enbd","ENBD","Purchase of AED 120.00 with Credit Card ending 1234 at NOON.COM, DUBAI. Avl Cr. Limit is AED 15,000.00",12000,l4="1234",m="noon",tag="online-saved-card")
log("enbd","ENBD","Purchase of AED 23.50 with Debit Card ending 4455 at CARREFOUR, DUBAI. Available balance is AED 3,200.10",2350,l4="4455",m="carrefour")
log("enbd","EmiratesNBD","Your Credit Card ending 1234 was used for AED 89.00 at AMAZON.AE on 02-Dec-26. Avl limit AED 9,000",8900,l4="1234",m="amazon",tag="online-saved-card")
log("enbd","ENBD","Cash withdrawal of AED 500.00 with Debit Card ending 4455 at ATM, DUBAI MALL. Available balance is AED 2,000.00",50000,l4="4455",tag="atm")
log("enbd","ENBD","Purchase of USD 14.99 with Credit Card ending 1234 at SPOTIFY, STOCKHOLM",1499,cur="USD",l4="1234",m="spotify")
log("enbd","ENBD","AED 7,500.00 has been credited to your account ending 5678.",750000,d="credit",l4="5678",tag="credit")
log("enbd","ENBD","Refund of AED 120.00 to card ending 1234 from NOON.COM",12000,d="credit",l4="1234",m="noon",tag="refund")
log("enbd","ENBD","AED 300.00 has been transferred from your account ending 5678 to AHMED K via ENBD Online.",30000,l4="5678",tag="transfer-out")
ign("enbd","ENBD","Your transaction of AED 120.00 on Credit Card ending 1234 at NOON.COM was declined due to insufficient funds.","declined")
ign("enbd","ENBD","Get AED 100 off at Noon when you pay with your Emirates NBD card. Use code NBD100. T&Cs apply.","promo")
ign("enbd","ENBD","Your Emirates NBD Credit Card statement for Nov 2026 is ready. Total amount due AED 1,250.00, minimum payment AED 100.00 due by 20 Dec.","statement")
ign("enbd","ENBD","Your available balance in account ending 5678 is AED 3,200.10 as of 02-Dec-26.","balance")
ign("enbd","ENBD","Your OTP for the online purchase of AED 120.00 at NOON.COM is 482910. Do not share.","otp")
ign("enbd","ENBD","AED 2,000.00 has been transferred from your account ending 5678 to your account ending 9012.","own-transfer")
log("enbd","ENBD","Payment of AED 1,250.00 received on your Credit Card ending 1234. Thank you.",125000,d="credit",l4="1234",tag="card-bill-payment")
# ---- ADCB
log("adcb","ADCB","Thank you for using your ADCB Debit Card ending with 1234 for AED 25.00 at SPINNEYS on 01-DEC-2026. Available balance is AED 1,000.",2500,l4="1234",m="spinneys")
log("adcb","ADCB","Your ADCB Credit Card XXX1234 was used for AED 349.00 at NAMSHI.COM on 01/12/2026. Avl. limit AED 5,000",34900,l4="1234",m="namshi",tag="online-saved-card")
log("adcb","ADCB","AED 3,000.00 credited to your account XXX5678 on 01/12/2026",300000,d="credit",l4="5678")
log("adcb","ADCB","Cash withdrawal of AED 1,000.00 from ADCB ATM using card ending 1234.",100000,l4="1234",tag="atm")
ign("adcb","ADCB","Dear Customer, enjoy up to 25% cashback at selected restaurants with ADCB cards. Visit adcb.com/offers. T&C apply.","promo")
ign("adcb","ADCB","Your ADCB card ending 1234 transaction of AED 99.00 at UBER was declined.","declined")
ign("adcb","ADCB","Your ADCB OTP is 123456 for AED 25.00 at SPINNEYS. Do not share with anyone.","otp")
# ---- FAB
log("fab","FAB","Purchase of AED 25.00 at SPINNEYS, DUBAI with your Credit Card ending 1234 on 01/12/2026 10:15. Available limit is AED 7,000.00",2500,l4="1234",m="spinneys")
log("fab","BankFAB","Your Debit Card ending 1234 has been used for AED 60.00 at TALABAT on 01-12-2026",6000,l4="1234",m="talabat",tag="online-saved-card")
log("fab","FAB","FAB: Your account ending 5678 has been credited with AED 15,000.00",1500000,d="credit",l4="5678")
log("fab","FAB","ATM withdrawal of AED 200.00 using card ending 1234 at FAB ATM, SHARJAH",20000,l4="1234",tag="atm")
ign("fab","FAB","FAB Rewards: Earn 3x points on dining this weekend. AED 50 off your next bill. Terms apply.","promo")
ign("fab","FAB","Transaction declined: AED 75.00 on card ending 1234 at STEAMGAMES. Please contact FAB.","declined")
# ---- Mashreq
log("mashreq","MASHREQ","Thank you for using your Mashreq Credit Card ending 1234 for AED 25.00 at SPINNEYS on 01-DEC-2026 10:15",2500,l4="1234",m="spinneys")
log("mashreq","Mashreq","AED 45.00 has been spent on your Mashreq Debit Card ending 7788 at KFC on 01-Dec-2026.",4500,l4="7788",m="kfc")
log("mashreq","MASHREQ","Your Mashreq Cashback Card ending with 9333 was used for a purchase of EUR .93 at ORACLE IRELAND 3531 IE on 25-NOV-2026",93,cur="EUR",l4="9333",m="oracle",src="reported")
log("mashreq","MASHREQ","Salary credited Dhs. 15000 to your account ending 9876",1500000,d="credit",l4="9876",tag="salary")
ign("mashreq","MASHREQ","Mashreq Neo: pay with Apple Pay and get AED 100 cashback. Offer valid till 31 Dec. T&C apply","promo")
ign("mashreq","MASHREQ","Your Mashreq Credit Card minimum payment of AED 150.00 is due on 12 Dec 2026.","due")
# ---- RAKBANK
log("rakbank","RAKBANK","Thank you for using your RAKBANK Credit Card ending 1234 for AED 25.00 at CARREFOUR on 01/12/2026",2500,l4="1234",m="carrefour")
log("rakbank","RAKBANK","Your RAKBANK Credit Card XXXX1234 has been charged AED 45.00 at NOON on 01/12/2026.",4500,l4="1234",m="noon",tag="online-saved-card")
log("rakbank","RAKBANK","Your a/c XXXX5678 has been debited with AED 300.00 for ATM",30000,l4="5678",tag="atm")
ign("rakbank","RAKBANK","RAKBANK: Win AED 100,000 with RAKBANK Cards. Apply now!","promo")
# ---- CBD / DIB / ADIB / EIB / HSBC / Citi / Liv / Wio
log("cbd","CBD","Your CBD Credit Card ending 1234 has been used for AED 80.00 at LULU HYPERMARKET on 01-Dec-2026",8000,l4="1234",m="lulu")
log("cbd","CBD","Transaction of AED 45.00 done on your Credit Card ending 1234 at CARREFOUR.",4500,l4="1234",m="carrefour")
log("dib","DIB","Dear Customer, your Card No. XXXX1234 was used for AED 45.00 at CARREFOUR on 12/03/2026. Available balance AED 1,000",4500,l4="1234",m="carrefour")
log("dib","DubaiIslamic","Your Dubai Islamic Bank card ending 1234 has been debited with AED 33.00 at NOON FOOD on 01/12/2026",3300,l4="1234",m="noon",tag="online-saved-card")
ign("dib","DIB","Dear Customer, get 50% off on Careem rides with DIB cards this December","promo")
log("adib","ADIB","Your Cr. Card XXX1234 was used for AED 45.00 at NOON.COM on 12-Mar-26.",4500,l4="1234",m="noon")
log("adib","ADIB","Purchase transaction of AED 45.00 on card ending 1234 at CARREFOUR was successful",4500,l4="1234",m="carrefour")
log("adib","ADIB","AED 1,000.00 has been withdrawn from your account as ATM transaction.",100000,tag="atm",src="bank-page")
log("eib","EmiratesIslamic","A purchase of AED 45.00 was made on your Emirates Islamic Credit Card ending 1234 at CARREFOUR.",4500,l4="1234",m="carrefour")
log("eib","EmiratesIslamic","AED 1,800.00 has been deducted from your account as POS transaction.",180000,src="bank-page")
log("eib","EmiratesIslamic","AED 1,000.00 has been debited from your Credit/Charge Card for cash advance at IMB BRANCH ATM 1, DUBAI.",100000,tag="atm",src="bank-page")
ign("eib","EmiratesIslamic","***CHEQUE RETURNED*** Your cheque number 987654 with amount AED 1,000.00 has been returned unpaid.","cheque",src="bank-page")
log("hsbc","HSBC","HSBC: AED 45.00 was spent on your card ending 1234 at CARREFOUR.",4500,l4="1234",m="carrefour")
log("hsbc","HSBC","Card ending 1234 was used for AED 45.00 at CARREFOUR on 12MAR26.",4500,l4="1234",m="carrefour")
log("citi","Citibank","Citibank: Your Citi Credit Card ending 1234 was charged AED 45.00 at CARREFOUR on 12/03/26.",4500,l4="1234",m="carrefour")
log("liv","LIV","Liv. You spent AED 45.00 at CARREFOUR with card ending 1234.",4500,l4="1234",m="carrefour")
log("liv","LIV","Liv. You received AED 1,000.00 from AHMED.",100000,d="credit",tag="credit")
ign("liv","LIV","Liv. Invite a friend and you both get AED 100. Share your code LIVFRIEND.","promo")
log("wio","Wio","You paid AED 18.00 to STARBUCKS with your Wio card ending 3344.",1800,l4="3344",m="starbucks")
log("wio","Wio","AED 18.00 spent at STARBUCKS with Wio card 3344",1800,l4="3344",m="starbucks")
# ---- Tabby / Tamara (notifications / email text)
log("tabby","Tabby","Your transaction of AED 75.00 at Namshi was successful.",7500,m="namshi",src="reported")
ign("tabby","Tabby","Your transaction of AED 75.00 at Namshi was declined.","declined")
ign("tabby","Tabby","Your next Tabby instalment of AED 125.00 is due on 5 Dec. Pay now to avoid late fees.","due")
# ---- telco / junk / non-bank senders
ign("junk","Etisalat","Your Etisalat balance is AED 4.50. Recharge AED 50 and get 100% bonus data.","telco")
ign("junk","etisalat","Dear customer, your bill of AED 289.00 for November is ready. Pay via My Etisalat app.","telco")
ign("junk","du","du: You have used 80% of your data. Add AED 55 to get 10GB more.","telco")
ign("junk","du","Recharge AED 100 today and win a trip to Maldives! T&C apply.","telco")
ign("junk","AD-NOON","Noon: Get AED 100 off your next order of AED 300+. Code: SAVE100","promo")
ign("junk","Careem","Your Careem trip fare was AED 23.00. Rate your driver.","non-bank-receipt")
ign("junk","AMAZON","Your Amazon.ae order of AED 89.00 has been shipped.","non-bank-receipt")
ign("junk","Talabat","Order #12345 of AED 60.00 is on its way!","non-bank-receipt")
ign("junk","DEWA","Your DEWA bill of AED 450.00 is due on 15 Dec.","due")
ign("junk","SALIK","Your Salik balance is AED 12.00. Recharge now.","balance")
ign("junk","+971501234567","Hi, can you send me AED 50 for lunch? thx","person")
ign("junk","AD-PROMO","Congratulations! You have won AED 5,000. Click http://bit.ly/x to claim.","promo")
# ---- adversarial junk: spend words, but not a bank transaction
ign("junk","Etisalat","AED 55.00 has been debited from your balance for the Entertainer Plus subscription.","telco")
ign("junk","du","Your payment of AED 289.00 has been received. Thank you for paying your du bill.","telco")
ign("junk","Talabat","Payment of AED 60.00 received for order #99213. Enjoy your meal!","non-bank-receipt")
ign("junk","Careem","You paid AED 23.00 for your ride. Receipt sent to your email.","non-bank-receipt")
ign("junk","NOON","Your order was charged AED 120.00 to your saved card. Track your order.","non-bank-receipt")
ign("junk","Amazon","AED 89.00 was spent on your Amazon Pay balance. Rate your purchase.","non-bank-receipt")
ign("junk","+971501112222","Bro I paid AED 200 to the landlord, you owe me AED 100","person")
ign("junk","ADNOC","Fuel purchase of AED 150.00 at ADNOC earned you 15 Rewards points.","non-bank-receipt")
ign("junk","Salik","AED 4.00 has been deducted from your Salik account for a toll at Al Barsha.","non-bank-receipt")
ign("junk","AD-EXCH","Your remittance of AED 1,000.00 to India has been credited. Rate 22.6","non-bank-receipt")
ign("enbd","ENBD","Your credit card limit has been increased to AED 25,000.00. Enjoy!","limit")
ign("enbd","ENBD","Reminder: AED 1,250.00 is due on your Emirates NBD Credit Card ending 1234 on 20 Dec.","due")
ign("fab","FAB","Your FAB Credit Card ending 1234 has an unbilled amount of AED 1,200.00. Pay to avoid interest.","due")
ign("adcb","ADCB","Your ADCB account ending 5678 is overdrawn by AED 150.00. Please deposit funds.","balance")
ign("mashreq","MASHREQ","Your Mashreq card ending 1234 has been blocked after 3 wrong PIN attempts. Spend limit AED 5,000 reset.","security")
ign("rakbank","RAKBANK","Reversal: AED 45.00 reversed on your card ending 1234 for the declined transaction at UBER.","reversal-notice")
log("rakbank","RAKBANK","AED 45.00 has been refunded to your card ending 1234 from UBER.",4500,d="credit",l4="1234",m="uber",tag="refund")
log("enbd","ENBD","Your Debit Card ending 4455 was used for AED 9.50 at NOON FOOD, DUBAI. Avl bal AED 100.",950,l4="4455",m="noon",tag="online-saved-card")
log("fab","FAB","Online purchase of AED 1,299.00 on card ending 1234 at APPLE.COM/BILL, CORK on 02/12/2026.",129900,l4="1234",m="apple",tag="online-saved-card")
log("adcb","ADCB","Your ADCB Credit Card XXX1234 was used for AED 15.00 at GOOGLE *YOUTUBE PREMIUM on 02/12/2026.",1500,l4="1234",m="youtube",tag="subscription")
# ---- format variants seen across banks
log("enbd","ENBD","Purchase of 45.00 AED with Credit Card ending 1234 at CARREFOUR, DUBAI",4500,l4="1234",m="carrefour",tag="amount-first")
log("enbd","ENBD","Purchase of AED 45.00 with Credit Card ending 1234 at CARREFOUR, DUBAI.\nAvl Cr. Limit is AED 15,000.00\nمشتريات بقيمة 45.00 درهم",4500,l4="1234",m="carrefour",tag="bilingual")
log("enbd","ENBD","Purchase of AED 1,250.75 with Credit Card ending 1234 at IKEA DUBAI FESTIVAL CITY",125075,l4="1234",m="ikea")
log("enbd","ENBD","Purchase of AED 4.00 with Debit Card ending 4455 at RTA PARKING, DUBAI",400,l4="4455",m="rta")
log("enbd","ENBD","Purchase of AED 10.00 with Credit Card ending 1234 at SALIK RECHARGE",1000,l4="1234",m="salik")
log("enbd","ENBD","Purchase of AED 200.00 with Credit Card ending 1234 at DEWA, DUBAI",20000,l4="1234",m="dewa",tag="bill-payment")
log("enbd","ENBD","Purchase of AED 55.00 with Credit Card ending 1234 at ETISALAT, DUBAI",5500,l4="1234",m="etisalat",tag="telco-merchant-is-real-spend")
log("enbd","ENBD","Purchase of AED 3.67 with Credit Card ending 1234 at APPLE.COM/BILL",367,l4="1234",m="apple")
log("enbd","ENBD","Purchase of INR 1,500.00 with Credit Card ending 1234 at SWIGGY, BANGALORE",150000,cur="INR",l4="1234",m="swiggy")
log("enbd","ENBD","Purchase of GBP 8.50 with Credit Card ending 1234 at TFL TRAVEL CH, LONDON",850,cur="GBP",l4="1234",m="tfl")
log("adcb","ADCB","Thank you for using your ADCB Credit Card ending with 1234 for AED 1,000.00 at DUBAI MALL SALE on 02-DEC-2026. Available limit is AED 4,000.",100000,l4="1234",m="dubai mall")
log("adcb","ADCB","Dear Customer, AED 45.00 has been debited from your account XXX5678 at ATM. ",4500,l4="5678",tag="atm")
log("adcb","ADCB","AED 45.00 withdrawn from account ending 5678 at ADCB ATM, ABU DHABI",4500,l4="5678",tag="atm")
log("fab","FAB","Your Credit Card ending 1234 has been used for AED 36.50 at DELIVEROO, DUBAI on 02/12/2026 21:40",3650,l4="1234",m="deliveroo",tag="online-saved-card")
log("fab","FAB","AED 20.00 debited from your account ending 5678 for ATM cash withdrawal",2000,l4="5678",tag="atm")
log("mashreq","MASHREQ","Thank you for using your Mashreq Debit Card ending 7788 for AED 12.00 at TIM HORTONS on 02-DEC-2026",1200,l4="7788",m="tim")
log("mashreq","Mashreq","AED 500.00 credited to your Mashreq account ending 9876 from AL FUTTAIM",50000,d="credit",l4="9876")
log("rakbank","RAKBANK","Thank you for using your RAKBANK Debit Card ending 5566 for AED 9.00 at COSTA COFFEE on 02/12/2026",900,l4="5566",m="costa")
log("cbd","CBD","Your CBD account ending 3344 has been credited with AED 8,000.00",800000,d="credit",l4="3344")
log("dib","DIB","Your DIB Card ending 1234 was used for AED 120.00 at AMAZON.AE on 02-Dec-26.",12000,l4="1234",m="amazon")
log("liv","LIV","Liv. You spent AED 8.00 at STARBUCKS with Card ending 1234.",800,l4="1234",m="starbucks")
log("adib","ADIB","Your ADIB Debit Card ending 1234 was used for AED 15.00 at LULU EXPRESS on 02-Dec-26",1500,l4="1234",m="lulu")
log("hsbc","HSBC","HSBC: Your card ending 1234 was used for AED 99.00 at NETFLIX.COM",9900,l4="1234",m="netflix")
log("citi","Citibank","Citibank: Your Citi Credit Card ending 1234 was charged AED 250.00 at ZARA on 02/12/26.",25000,l4="1234",m="zara")
log("eib","EmiratesIslamic","A purchase of AED 75.00 was made on your Emirates Islamic Debit Card ending 1234 at SPINNEYS.",7500,l4="1234",m="spinneys")
# more junk
ign("enbd","ENBD","Dear Customer, your Emirates NBD debit card ending 4455 will expire in 30 days. Visit any branch.","notice")
ign("enbd","ENBD","Congratulations! You have earned AED 50 cashback on your spend. Cashback will be credited in 7 days.","promo")
ign("adcb","ADCB","Dear Customer, your ADCB Credit Card ending 1234 payment of AED 500.00 is overdue. Pay now to avoid charges.","due")
ign("fab","FAB","Pay your FAB bill by 10 Dec and win AED 10,000. Terms apply. Reply STOP to opt out.","promo")
ign("mashreq","MASHREQ","Mashreq: your card ending 1234 spend limit AED 2,000 has been set as requested.","settings")
ign("rakbank","RAKBANK","Welcome to RAKBANK! Your account ending 5678 is now active. Minimum balance AED 3,000.","notice")
ign("dib","DIB","DIB: Dear customer, AED 500 is pre-approved for you on your card ending 1234. Apply: dib.ae/loan","promo")
ign("junk","Etisalat","Dear customer, AED 5.00 will be deducted from your balance daily for Entertainer Pass. Reply CANCEL to stop.","telco")
ign("junk","du","du: Your bill for Nov is AED 399.00. Auto-pay will charge card ending 1234 on 5 Dec.","telco-future")
ign("junk","ADCB","Your ADCB Hayyak balance is AED 120.00","balance")
ign("junk","Uber","Your Uber trip receipt: AED 45.00 charged to card ending 1234","non-bank-receipt")
ign("junk","Netflix","Your Netflix payment of AED 55.00 to card ending 1234 will be processed tomorrow.","future-notice")
json.dump(C, open(pathlib.Path(__file__).parent.parent/"test/fixtures/capture/corpus.json","w"), indent=1)
print(len(C), "cases")
