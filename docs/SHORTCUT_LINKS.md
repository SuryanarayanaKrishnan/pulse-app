# iPhone capture: shortcut links and what iOS forbids

## One-link setup on iOS 27 (preferred)

iOS 27 lets a shared shortcut carry its automation trigger (MacStories iOS 27
review: shared automations arrive "disabled by default" and keep the creator's
settings once switched on). So Pulse ships the automation itself, and a user
does **three steps**: Add to Shortcuts, switch it on, Test it.

The links live in the signed `capture_setup` content pack (`pulse` repo
`data/packs/capture_setup.json`, bundled copy in `assets/packs/`), so adding or
replacing one needs no app build. With no link, or on iOS 26 and older, the
app shows the hand-built guide (5 steps + test).

### Build them once (surya, on an iPhone on iOS 27 with Pulse installed)

`Pulse Wallet Payment`
1. Shortcuts > + (new shortcut). If it opens "Describe a shortcut", switch to
   the classic editor.
2. Add the Wallet / Transaction automation trigger: Any card, Run
   Immediately, Notify When Run off.
3. Add action **Record Payment** (Pulse). Tap Payment, choose **Shortcut
   Input**. If Shortcut Input is not offered, choose the trigger's own
   variable and tell us (the in-app test then can't feed it text).
4. Name it exactly `Pulse Wallet Payment`. Share > Copy iCloud Link.

What Pulse reads from the wallet tap, from now on: labelled lines, so the
order never matters. The Shortcut's text should be

```
Merchant: <Shortcut Input's Merchant>
Amount: <Shortcut Input's Amount>
Card: <Shortcut Input's Card or Pass>
```

Apple's own names (`Transaction`, `Card or Pass`, `Name`) are read too, one
field per line or separated by `;`. An amount starting with `-` is a refund.
Older Shortcuts that pass the bare notification text still work: the card's
name (the notification's title, such as "Emirates NBD Visa Platinum"), the
shop (its subtitle) and the amount (its body), in any order; a line naming a
card or a bank is never taken for the shop
(`ShortcutTransaction.fromWalletText`, `lib/capture/apple_shortcut.dart`).

`Pulse Bank SMS`
1. New shortcut, Message automation trigger: Sender empty, Message Contains
   `AED`, Run Immediately.
2. Action **Record Bank SMS** (Pulse), Message = **Shortcut Input**, then tap it and choose **Content** (the message text; the whole message object can fail to convert, tester report 2026-12-06).
3. Name it exactly `Pulse Bank SMS`. Share > Copy iCloud Link.

Put both links in `data/packs/capture_setup.json` (pulse repo) and bump its
version (`scripts/content.py bump capture_setup`). Phones pick them up on next
open.

### What "Test it" checks

It opens `shortcuts://x-callback-url/run-shortcut?name=<name>&input=text&text=PULSE SETUP TEST ...`
and Shortcuts comes back with `pulse://setup-test?source=..&result=ok|error|cancel`.
Input carrying `PULSE SETUP TEST` is recorded as a passed test and never stored
as a transaction. It proves the shortcut is installed and passes its input to
Pulse. It cannot see the on/off switch: the first real payment does, and Home's
"nothing arrived yet" card covers that.

**Unproven until a real iOS 27 phone runs it:** that a shared automation keeps
Run Immediately; that running a shortcut that contains a trigger via the URL
scheme runs its actions with the given text as Shortcut Input; that iOS 27
passes the Wallet transaction as Shortcut Input in a trigger-in-shortcut.

## Older iOS

Pulse has four capture paths on iPhone. All four are required parts of setup
(the user may "Skip for now" and is reminded on Home):

| Path | Trigger | Runs |
| --- | --- | --- |
| Apple Pay / Wallet | Wallet automation | Pulse Wallet Payment |
| Bank SMS | Message automation | Pulse Bank SMS |
| Screenshot and Back Tap | Back Tap, Action Button, share sheet | Capture to Pulse |
| Ask after shopping apps | App automation, "Is Closed" | Pulse Ask then Capture |

The actions themselves (Record Payment, Record Bank SMS, Capture to Pulse, Ask
then Capture) ship inside the app as App Intents
(`ios/Runner/ShortcutCapture.swift`) and appear in Shortcuts, Spotlight, Siri
and the Action Button picker with no setup. What users cannot get without
building it is the multi-action wrapper shortcuts below. iOS imports only
**signed** shortcuts from an iCloud share link, and we cannot sign without a
Mac or iPhone, so each wrapper is built once on a real iPhone and its link is
pasted into the build config.

## Build each shortcut once (surya, on an iPhone with Pulse installed)

For each shortcut: open Shortcuts, tap +, add the actions listed, name it
**exactly** as shown (the app runs and lists it by name), then tap the shortcut's
(i) / share, **Share > Copy iCloud Link**. Paste the link into the dart-define
shown, for example
`--dart-define=SHORTCUT_LINK_WALLET=https://www.icloud.com/shortcuts/abc123`
(CI secrets or `tool/` scripts, wherever other dart-defines live). Only links of
the form `https://www.icloud.com/shortcuts/<id>` are accepted; anything else is
treated as "not set" and the app falls back to hand-built steps.

Open each shortcut's (i) details and turn **off** "Show in Share Sheet" unless
stated, and leave "Pin in menu bar" off.

### 1. `Pulse Wallet Payment`  (`SHORTCUT_LINK_WALLET`)
Details: leave the accepted input type as Any.
Actions:
1. **Get Details of** `Shortcut Input`, detail **Amount**.
2. **Get Details of** `Shortcut Input`, detail **Merchant** (Name).
3. **Get Details of** `Shortcut Input`, detail **Card or Pass**.
4. **Record Payment** (Pulse): Amount = result of step 1, Merchant = result of
   step 2, Card = result of step 3.

VERIFY on device: when run from a Wallet automation, the exact detail names in
step 1-3 depend on what iOS offers for a Wallet transaction. If "Get Details"
does not list them, use the Wallet automation's own variables inside this
shortcut by instead building the Wallet automation with Record Payment directly
(the app shows that fallback when the link is empty) and tell us.

### 2. `Pulse Bank SMS`  (`SHORTCUT_LINK_BANK_SMS`)
Actions:
1. **Record Bank SMS** (Pulse): Message = `Shortcut Input` > **Content**. Leave Sender empty.

(The action also works with no wrapper: it takes the previous action's output,
or the Message automation's Shortcut Input, automatically. The wrapper exists so
the guided flow is one "Run Shortcut" pick.)

### 3. `Capture to Pulse`  (`SHORTCUT_LINK_CAPTURE`)
Details: turn on **Show in Share Sheet**, accept Images.
Actions:
1. **Take Screenshot**
2. **Capture to Pulse** (Pulse), Screenshot = Screenshot.

Keep it to these two actions and test Back Tap. (Sending an image from the
share sheet works with the Pulse action alone, which takes the image directly.)

### 4. `Pulse Ask then Capture`  (`SHORTCUT_LINK_ASK_CAPTURE`)
Actions:
1. **Get Latest Screenshots**, Count 1.
2. **Ask then Capture** (Pulse), Screenshot = Latest Screenshots. (The action
   asks "Log that order?" itself; no Show Alert action is needed.)

After building all four, run each once from Shortcuts to be sure it saves without
prompting for extra input, then copy the links.

## Test each path on a device before release
- Wallet: set up the automation per the in-app steps, pay with a card, confirm
  the setup screen shows "It works".
- Bank SMS: text `Purchase of AED 12.00 at TEST using card ending 0000` (the
  in-app Bank SMS guide shows it). Within 30 seconds it should show "It works".
- Screenshot: Back Tap with a receipt on screen.
- Ask then capture: close a ticked shopping app with a fresh order screenshot.

## Real URL schemes the app uses
Only schemes Apple documents for Shortcuts:
- `shortcuts://` opens the Shortcuts app.
- `shortcuts://create-shortcut` opens a new shortcut editor.
- `shortcuts://run-shortcut?name=<name>` runs a shortcut by name (used by "Run
  it now" on the screenshot path).
- `https://www.icloud.com/shortcuts/<id>` opens the iOS "Add Shortcut" sheet.

There is **no** scheme for the Automation tab, for creating an automation, for
Back Tap or for Accessibility settings. We do not use `App-Prefs:` (private API,
App Store rejects it).

## Links into Pulse (`pulse://`)

| Link | What it does |
| --- | --- |
| `pulse://ingest?amount=..&merchant=..&card=..[&currency=..&ts=..&direction=..][&t=<key>]` | Adds one payment |
| `pulse://ingest?text=..&sender=..[&t=<key>]` | Reads a whole bank text on the phone, like Record Bank SMS |
| `pulse://voice` | Opens Log by voice, ready; the microphone starts when the person taps it |
| `pulse://setup-test?source=..&result=..` | Shortcuts coming back from the guide's "Test it" |
| `pulse://which-card`, `pulse://review`, `pulse://gmail`, `pulse://login-callback` | Open those screens |

### `pulse://ingest` and the link key

The Shortcuts Pulse sets up (Wallet, Bank SMS, screenshot) use Pulse's own
actions (Record Payment and friends), not links, so they are not affected by
anything below and keep saving without a prompt.

A hand-made Shortcut that uses **Open URL** with a `pulse://ingest` link:

- With `&t=<key>` at the end of the link, where the key is this phone's link
  key, the payment saves straight away, as before, and Pulse goes back Home.
- With no key, or a key that is not this phone's, Pulse shows **Add this
  payment?** (or **Add this bank text?**) with the amount, shop and card it
  read, and saves only when the person taps **Add**. **Don't add** saves
  nothing.
- After **Add**, the screen offers **Copy key** and **Open Shortcuts**: paste
  the copied `&t=...` at the very end of the Shortcut's Open URL link, and
  that Shortcut saves without asking from then on.

The key is made on this phone the first time it is copied, is kept on the
phone only, is never part of a saved payment, and is compared in constant
time (`IngestTokenStore.check`, `lib/capture/apple_shortcut.dart`). The `t`
field is dropped before a link is read, so a Shortcut that gains the key maps
to the same payments as before (a re-run within minutes is still one payment).

**Updating from build 4c9b43d:** Shortcuts made before the key existed carry
no `t`. They keep working: each run shows the question once and saves on one
tap, and the screen offers the key so the Shortcut can be updated.

### `pulse://voice`

Any link can open the voice sheet, so a link opens it ready with the
microphone off; it listens after the person taps the microphone. The app
icon's long-press **Log by voice** and the iPhone **Log by voice** action
(Siri, Spotlight, the Action button) start listening at once, and also start
a sheet a link has just opened.

### Android

Android opens only the `pulse://` hosts listed in
`android/app/src/main/AndroidManifest.xml`: `which-card`, `review`, `gmail`
and `login-callback` (`androidLinkHosts`, `lib/core/router/router.dart`; a
test keeps the two the same). Any other `pulse://` link goes Home and does
nothing. On both platforms, a link in any other scheme goes Home too. Capture on Android reads
notifications and texts itself, so it has no `ingest`, `voice` or
`setup-test` links.

## What iOS strictly forbids automating
UI copy must never promise otherwise.
- An app cannot create a personal automation (Wallet, Message, App closed). The
  user taps Automation, +, the trigger, and Next themselves.
- An app cannot switch an automation from "Run After Confirmation" to "Run
  Immediately", nor turn off "Notify When Run". The user must do it per
  automation.
- An unsigned or hand-made `.shortcut` file cannot be imported. Only signed
  files or iCloud share links work, hence the one-time build above.
- Back Tap is bound only in Settings > Accessibility > Touch > Back Tap. Apps
  cannot set it or deep link to it. The Action Button likewise.
- An App Intent cannot take a screenshot. "Capture to Pulse" needs Take
  Screenshot (or an image from the share sheet or Get Latest Screenshots) before
  it.
- An app cannot read SMS or Wallet data itself on iOS; capture works only when a
  Shortcuts automation hands the text or transaction to the app.
- A Message automation may not fire for texts you send to yourself; the test
  hint says to have someone else send it if it fails.

## Merchant hold / settlement emails (EV charging, hotels, car rental)

A merchant such as Regeny blocks AED 100 on the card, then settles the real charge (say AED 14.85) and
releases the rest. Pulse reads those emails (`lib/core/engine/holds.dart`) and the bank's own alerts so the
100 is never counted next to the 14.85: one row, pending while only a hold, the final amount once settled,
removed if released or never settled within 7 days.

On iPhone, with no Google sign-in: Shortcuts > Automation > New > **Email** > Sender `regeny.ae` (add other
merchants the same way) > Run **Pulse Bank SMS** with the email's content. The text goes through the same
ingest as a bank SMS; nothing else in the inbox is read. On Android and with Gmail connected the same text
arrives from the mail source.
