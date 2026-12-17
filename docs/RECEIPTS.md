# Email receipts (app, subscription and marketplace)

Status: live on the existing Gmail connection (#404). The bank-email fill's
short-lived read-only token is reused — no second OAuth — and the receipt
scan runs on the same connect/resume cadence (at most every 3h), and in the
background read (#428). Each scan reads the last 14 days, then older months
back to a year a 31-day slice at a time (at most 1,500 messages a scan,
`receipts.lookbackTo` marks how far it got; a mailbox that could not be read
holds it there). A receipt over six months old with no charge to link is not
held for Review. Seen message ids and content resends across inboxes never
double-count.

## What it does

Receipt emails are parsed on the phone (`lib/core/engine/receipts/`). A parsed
receipt is linked to a card charge that already exists, and enriches it:
item-level notes, fee and promo lines, a better category (groceries vs dining,
from line items) and a link to the email (its message id). The bank amount,
date and merchant are never changed. A receipt never creates spend: with no
matching charge it is held for 5 days (`holdDays`) and then offered for review.

Matching (`receipt_matcher.dart`): same card last 4 when both sides know it;
amount equals the total, or the total less a discount line, within AED 1 or
0.5%, or up to 15% above it (tip, VAT); date within 3 days; merchant similar;
debit only; a charge that already has a receipt is skipped. Two equally good
charges are ambiguous: nothing is linked and the user picks. Emails with no
amount (noon "order accepted") match on merchant and same-day time only and
never get an invented total. The "ENBD noon One Visa Card AED x" line in noon
emails is cashback, not a charge, and is kept separately.

## Privacy

* Raw email bodies are parsed and dropped: never stored, never synced.
* Stored: `transactions.receipt_ref` (message id) and `receipt_notes`
  (extracted text), schema v9, both synced like other transaction columns;
  held receipts as extracted fields in `app_settings` (device-local).
* Analytics: only `receipt_matched` with `merchant` in noon, talabat, careem,
  other (`event_schema.dart`). No order ids, items, venues or amounts.
* No paid services; nothing leaves the phone except the read-only Gmail
  request itself.

## Gmail

`GmailBackedReceiptSource` (`lib/data/local/gmail_receipt_source.dart`)
searches every active connected mailbox with the narrow query and skips a
mailbox that needs re-auth. Search query (nothing else in the mailbox is
read): known receipt senders (noon, Talabat, Careem, Amazon, Anthropic,
OpenAI, Netflix, Spotify, Apple, Tesla, Google, Microsoft, Adobe, YouTube,
PayPal, Stripe, Deliveroo) with receipt-like subjects
(order/receipt/shipment/invoice/subscription/payment/renewal),
`after:YYYY/MM/DD -category:promotions -filename:pdf`.
Generic parsing needs payment evidence plus a total; promos never confirm.

## Fixtures and what is verified

* `test/fixtures/receipts/noon/`: five anonymised plain-text renderings of real
  noon emails (food order accepted x2, order confirmed, supermall order
  confirmed, shipment delivered). The noon parser is written against these.
  Other noon layouts (returns, partial shipments, HTML structure) are unseen.
* `test/fixtures/receipts/synthetic/`: INVENTED Talabat and Careem emails that
  imitate typical receipt structure. **No real Talabat or Careem receipt was
  available; those layouts are unverified** and their results carry
  `verified: false`.

## Merchant offers

`assets/merchant_offers.json` (version 1) holds INVENTED example offers (card x
merchant cashback). `merchantCardHint` (`merchant_offers.dart`) reuses
`checkCard` from the card value engine to say "right/wrong card for noon". All
output is labelled estimate, unverified. It is not yet shown in the UI.
