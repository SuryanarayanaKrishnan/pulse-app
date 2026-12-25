# Purchase verification (#653)

How Pulse decides a store purchase is real before it unlocks Plus, what
that can't catch, and the server check we can add later. Part of the
billing work in #648. Billing is off unless the build is made with
`--dart-define=PULSE_BILLING=store`; nothing here runs in the beta build.

Code: `lib/core/billing/purchase_verifier_impl.dart` (`StorePurchaseVerifier`)
and `lib/core/billing/verify/`. Tests: `test/billing/purchase_verifier_test.dart`
with fixtures in `test/billing/fixtures/` (test-only keys, see the README
there).

## The rule

`verify(purchase)` returns a `VerifiedPurchase` or null.

| Result | Unlocks Plus | Completed with the store |
|---|---|---|
| null (can't be trusted) | No | No |
| `VerifiedPurchase`, active | Yes | Yes |
| `VerifiedPurchase`, revoked or past `expiresAt` | No | Yes (finishing an old renewal or a refund is correct) |

`VerifiedPurchase.entitlesAt(now)` (in `verify/verify_outcome.dart`) gives the
"active" answer. The reason for a null is kept in `lastRejection` and passed
to `onRejected`; only the reason is logged, never purchase data.

## What is checked on the phone

### iPhone (StoreKit 2)

The plugin (`in_app_purchase_storekit` 0.4.17, StoreKit 2 by default) gives an
`SK2PurchaseDetails`. Its `serverVerificationData` is the transaction's signed
JWS; `localVerificationData` is StoreKit's JSON of the same transaction.

StoreKit checks Apple's signature (ES256, x5c chain to Apple's root) on the
phone and marks each transaction verified or unverified. The plugin drops
unverified ones from `Transaction.updates`, `unfinished`,
`currentEntitlements` and restore, **but not from the purchase call itself**:
a just-bought transaction StoreKit marked unverified still arrives as
"purchased". So the verifier:

1. Looks the transaction id up in StoreKit's verified lists
   (`Transaction.unfinished` + `Transaction.currentEntitlements`). Not there:
   refused (`notVerifiedByStore`).
2. Decodes StoreKit's verified JWS for that id (not the purchase's own copy)
   and checks:

| Field (`JWSTransactionDecodedPayload`) | Check |
|---|---|
| `bundleId` | equals the app's id, read at run time (`package_info_plus`; `com.pulse.pulse` if that fails) |
| `productId` | a Plus product, and the one the plugin reported |
| `transactionId` | the one the plugin reported |
| `type` | `Auto-Renewable Subscription` |
| `environment` | `Production` always; `Sandbox` unless `allowSandbox: false` in a release build; `Xcode` only in debug/profile; anything else refused |
| `expiresDate` | becomes `expiresAt` (required) |
| `revocationDate` | present: `revoked: true` (refund or revoked Family Sharing) |
| `offerType` = 1 with `offerDiscountType` `FREE_TRIAL` (or absent) | `inTrial: true` |

`allowSandbox` defaults to true on purpose: TestFlight builds and App Review
buy in the sandbox with release builds, so refusing Sandbox would block
testing and get the app rejected. Only testers the developer creates in App
Store Connect can buy in the sandbox.

Not re-checked in Dart: Apple's certificate chain. No package in the app can
verify X.509 chains and ES256 robustly, so StoreKit's own check is relied on
(step 1 makes sure we only read what StoreKit verified). Whether a
subscription will renew is in StoreKit's renewal info, not the transaction;
the subscription status read (#654) refines `willRenew`. StoreKit 1 receipts
are refused (`unsupported`).

### Android (Google Play)

The plugin gives a `GooglePlayPurchaseDetails`: `localVerificationData` is
Play's purchase JSON (`originalJson`), `billingClientPurchase.signature` its
signature.

| Step | Check |
|---|---|
| Signature | RSASSA-PKCS1-v1_5 with SHA-1 over the exact JSON bytes, against the Play licence key. Done in plain Dart (`verify/rsa_pkcs1.dart`): the full encoded message is rebuilt and compared in constant time; keys under 2048 bits are refused. Nothing in the JSON is read before this passes. |
| `packageName` | the app's id |
| `productId` / `productIds` | a Plus product, and the one the plugin reported |
| `purchaseToken` | present, and the one the plugin reported |
| `purchaseState` | 0 (purchased; 4 is pending, anything else refused), and the plugin's `PurchaseStateWrapper.purchased` |
| `autoRenewing` | becomes `willRenew` |

The key is `--dart-define=PLAY_LICENSE_PUBLIC_KEY=<base64>` from Play Console
(the app > Monetization setup > Licensing). It is public by design but only
exists once the app is created. Without it, Play purchases never unlock and
the app logs that once.

Expiry: Play's purchase JSON has none. `expiresAt` is the first renewal
boundary after now: purchase time plus whole months or years. It is an
estimate refreshed on every store query (Play lists a subscription only
while it is active), and can be off around a free trial, a grace period,
an account hold, a pause or a plan change.

## Limits of on-phone checks

| Limit | What it means | How much it matters at launch |
|---|---|---|
| Rooted or jailbroken phones | A modified app or a hooked StoreKit / Play Billing can skip any check on the phone | Small: affects only that one phone, needs effort, and Pulse keeps no shared paid content to steal |
| Refunds and chargebacks seen late | The phone learns of a refund only when the store tells it (iOS: `revocationDate` on the next read; Play: the purchase disappears from the next query). Offline, Plus stays on until the cache's limit (#651) | Small: a few days of Plus at most |
| Play expiry is an estimate | See above | Small: the store is read again on every launch |
| No cross-device view | Each phone checks its own store account | None for a single-person app |

This is the normal setup for a launch-size app.

## Server option (documented, not built)

Recommended **after launch**, once there are paying users or signs of abuse.

### What it adds

* The exact status, expiry, renewal and refund of every subscription, from
  Apple and Google directly, instead of the phone's view.
* Refunds, cancellations, billing retry and grace periods pushed to us as
  they happen.
* Apple's certificate chain checked on the server with Apple's own library.

### Pieces

| Piece | What it does | Cost |
|---|---|---|
| Small endpoint on the existing Oracle Cloud Always Free backend | Phone sends the purchase (JWS or Play purchase token); server checks it and answers active / expiry | AED 0 (Always Free) |
| App Store Server API | Server asks Apple for a transaction or subscription status; Apple's App Store Server Library (free, open source) verifies the signed data | AED 0 (no fee) |
| App Store Server Notifications V2 | Apple posts renewals, refunds, expiries to an HTTPS URL on our backend | AED 0 (needs HTTPS with a valid certificate, e.g. Let's Encrypt, free) |
| Google Play Developer API (`purchases.subscriptionsv2.get`) | Server asks Google for a subscription's state and expiry | AED 0 (no fee; default quota far above our size) |
| Play Real-time developer notifications | Google publishes changes to a Google Cloud Pub/Sub topic; our server pulls or receives them | AED 0 inside Pub/Sub's free tier (10 GiB of messages a month; we'd send a few MB) |

**Expected cost at launch scale: AED 0 a month.**

One caveat for the owner: Google Cloud asks for a billing account (a card on
file) on the project before Pub/Sub can be turned on, even when usage stays
inside the free tier. If that isn't wanted, skip Pub/Sub: the server can call
the Play Developer API when the app opens (no card needed), and only
real-time Play notifications are lost. A budget alert at AED 1 would catch
any surprise.

### What only the owner can create

| Store | What to create | Where |
|---|---|---|
| Apple | An In-App Purchase key (issuer id, key id, `.p8` private key) for the App Store Server API | App Store Connect > Users and Access > Integrations > In-App Purchase |
| Apple | The notifications URL (production and sandbox), version 2 | App Store Connect > the app > App Information > App Store Server Notifications |
| Google | A Google Cloud project and a service account with a JSON key; turn on the Google Play Android Developer API | Google Cloud console |
| Google | Invite the service account's email with "View financial data" and "Manage orders and subscriptions" | Play Console > Users and permissions |
| Google (optional) | A Pub/Sub topic, give `google-play-developer-notifications@system.gserviceaccount.com` publish rights, enter the topic | Google Cloud console; Play Console > Monetization setup > Real-time developer notifications |

Keys and the service account JSON live only on the server, never in the
app or this public repo.

### Rough size of the work

| Part | Estimate |
|---|---|
| Endpoint + Apple verification (App Store Server Library) | 1–2 days |
| Play Developer API check | 1 day |
| Notifications (Apple V2 + Play RTDN) and storing status | 1–2 days |
| Phone: ask the server first, fall back to the on-phone check offline | 1 day |
