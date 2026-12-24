# Release QA on iPhone SE (3rd generation)

Commit 4c761e5, run 51586058888 (2026-12-24 13:32 UTC)

**20/20 journeys passed**

| Journey | Result | Why |
|---|---|---|
| setup | PASS |  |
| cards_accounts | PASS |  |
| manual_add | PASS |  |
| capture_dedupe | PASS |  |
| review_home | PASS |  |
| statement | PASS |  |
| gmail_fill | PASS |  |
| voice | PASS |  |
| splits | PASS |  |
| budget | PASS |  |
| wealth_car | PASS |  |
| wealth_fd | PASS |  |
| wealth_bond | PASS |  |
| wealth_ppf | PASS |  |
| wealth_gratuity | PASS |  |
| health_claim | PASS |  |
| home_currency_inr | PASS |  |
| wealth_delete_all | PASS |  |
| ask_pulse | PASS |  |
| sheets_scroll | PASS |  |

## Notes

- setup answered prompt: card due reminders, Not now
- setup answered prompt: found card, Not now
- setup answered prompt: No thanks
- setup cards after setup: Darna Infinite Privilege
- capture_dedupe added: Zxq Trading Llc 33.0, Noon 120.0
- review_home answered 1 transfer question(s)
- gmail_fill fill: GmailFillPhase.done read=3 added=2
- gmail_fill added: ENOC 64.25, IKEA 210.0
- voice carrefour heard="" saved="AED 50.00 · Carrefour" split=""
- voice vox-split-kp heard="" saved="AED 100.00 · VOX Cinemas" split="Your share AED 50.00 · KP owes you AED 50.00"
- voice set-al-sham heard="" saved="AED 100.00 · Set Al Sham" split=""
- voice added: Set Al Sham 100.0 dining mine=100.0, VOX Cinemas 100.0 entertainment mine=50.0, Carrefour 50.0 groceries mine=50.0
- splits balances: {Sara: 87.92, Ali: 86.67, KP: 50.0}
- budget Build my budget is not in reach on Budget once there is spending; found it by scrolling
- budget budget planned=6200.0 spent=470.17
- ask_pulse Q1 "hi" -> "Hi! You can ask me things like "how much did I spend on food this month", "move my last Starbucks payment to Eating out", "which card should I use at Carrefour" or "open Budget". I check with you before I change anything." (0s, at /home, proposals=0)
- ask_pulse Q2 "how much did I spend on groceries this month" -> "You spent AED 92.50 on Groceries (budget AED 125.00) this month." (0s, at /home, proposals=0)
- ask_pulse Q3 "how much did I spend at Spinneys" -> "You spent AED 42.50 at Spinneys this month (1 payment)." (0s, at /home, proposals=0)
- ask_pulse Q4 "show me my budget" -> "Opening Budget." (0s, at /budget, proposals=0)
- ask_pulse Q5 "open my cards" -> "Opening Cards." (0s, at /cards, proposals=0)
- ask_pulse Q6 "what was my biggest expense this month" -> "This month you have spent AED 470.17 of AED 6,200. Most went to Dining & Delivery AED 135.00 (over its AED 90.00 budget), Shopping AED 120.00 of AED 130.00, Transport & Fuel AED 64.25 of AED 225.00. Biggest payment: Noon AED 120.00 on 24 Dec." (0s, at /home, proposals=0)
- ask_pulse Q7 "add 25 aed coffee at starbucks" -> "Here is the change. Confirm to apply it." (0s, at /home, proposals=1)
- ask_pulse Q8 "how much is left in my budget" -> "You can spend about AED 625.00 today. AED 5,000 is free until payday, 8 days away, after bills and card dues." (0s, at /home, proposals=0)
- ask_pulse Q9 "who owes me money" -> "Sara owes you AED 87.92; Ali owes you AED 86.67; KP owes you AED 50.00." (0s, at /home, proposals=0)
- ask_pulse Q10 "which card should I use at carrefour" -> "Use Mashreq 24X7 Cashback for groceries: about 2.0% back. Next best: Emirates NBD Darna Infinite Privilege, 0.4%." (0s, at /home, proposals=0)
- sheets_scroll screen 375x667 pt
