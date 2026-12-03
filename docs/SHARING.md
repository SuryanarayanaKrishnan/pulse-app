# Sharing between phones (couple mode and split groups)

Two features let data reach another person's phone: **couple mode** (Household: shared budgets, goals, net worth) and **split groups shared with friends who use Pulse**. Both use one mechanism, and the server can read neither.

## How it works

* Each shared thing is a **log** of the sync engine (`lib/core/sync`): a couple's household, or one split group. Phones write AES-256-GCM encrypted segments; each segment's name is bound into its encryption.
* The key is 32 random bytes made on the first phone. It only travels inside the **invite** (QR or code for a household; a message with a `PULSE-SP1-...` code for a split group).
* The segments live on our backend's **share relay** (`/v1/share/<channel>`, pulse `README.md` "Share relay"). The channel id is random. To read or write, a phone sends a token derived from the key (HKDF purpose `share.relay.token`); the relay keeps only a SHA-256 of the token. Without the invite you get 403, and wrong tokens are throttled.
* The relay sees: that a channel exists, which accounts write to it, how many segments, their sizes and times. It never sees names, amounts, titles, members or the key. `test/live` decrypts nothing on the server side and checks the stored bytes contain no name, title or amount.
* The old plaintext `/v1/splits` and `/v1/households` endpoints were removed from the backend (2026-12).

## Split groups with friends (`lib/core/splitshare`, `lib/data/split_share_service.dart`)

What a person does:

1. In a group, tap **Invite to Pulse**, type your name once (remembered), tap **Send** next to a person. The share sheet opens with a short message and the code (WhatsApp or any app).
2. The friend copies the message, opens Pulse > Splits > **Join a friend's group**. The code is found in what they copied; the button says "Join Flat 4B as Ali". One tap.
3. From then on both phones show the same group. When a friend adds an expense they paid and you are in it, your share appears in **your transactions** (once, as `split_<expense id>`), and in your budget. If they delete it, your share goes too. Settling works both ways: one says "I paid", the other taps Confirm.

Rules:

* Everyone in the group edits the same rows (group name, people, expenses, settlements), merged per field, last writer wins.
* Each phone calls its own person `me`; the bridge swaps `me` for that person's real id on the way out (also inside an expense's participants and shares) and back on the way in. My own row keeps reading "You" on my phone; others see the name I typed.
* Never in the log: phone numbers, IBAN digits, which of my transactions an expense came from. Allow-list: `splitColumns` in `lib/core/splitshare/split_share.dart`.
* The invite is per person, so nobody has to pick who they are. Anyone holding a code can read the group, so it is meant for that person only.
* Which groups are shared, and their keys, are kept in `app_settings` inside the encrypted database, so an encrypted backup restore keeps them shared. The log position is a file beside the database (a restored phone starts as a new device, which is safe).
* Deleting a shared group on your phone stops sharing on your phone only; the others keep theirs.
* Sync runs a few seconds after a change, when the app comes to the front, and when a group is opened. There are no push notifications yet, so a friend's change shows the next time you open the app or the group.

## Tests

* `test/splitshare/split_share_test.dart`: invite code, id swapping, relay token.
* `test/flows/split_share_flow_test.dart`: two phones on the real provider graph through an in-memory server: invite, join, both directions of expenses, a delete, settle and confirm, budgets, and the server holding only ciphertext.
* `test/live/two_phones_live_test.dart`: the same journey, plus couple mode and a stranger being refused, with **two different accounts against the real backend** (CI job "Two phones (real server)" starts the pulse API on Postgres). Skipped unless `PULSE_LIVE_API` is set.

## Not yet confirmed

* Two real phones over the internet (the code paths are the same as the CI job, but no device run yet).
* The iOS share sheet and clipboard read on a device (iOS shows a "pasted from" notice when Join reads the clipboard).
* Push notifications for a friend's change (not built).
