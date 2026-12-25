# Pulse Pro billing: store runbook and tests (#648, #655, #657)

The paid plan is called **Pro** in everything people see (#709). Code keeps the older internal name `Plus` (`Plan.plus`, `PlusFeature`, the `/plus` route, the beta keys), so saved state reads without a migration.

Real billing is built but **off by default**. A build made without `--dart-define=PULSE_BILLING=store` is the
friends-and-family beta: test checkout, nothing charged, no store code touched (`docs/ENTITLEMENT.md`).
This page is what the owner does in Apple's and Google's consoles, in order, and what the tests can and can't prove
before those accounts exist.

Nothing on this page is done by an agent. Every paid step, store step, release, TestFlight upload and price change
needs the owner's yes.

## 1. Owner steps, in order

| # | Step | Where | Cost | Notes |
|---|---|---|---|---|
| 1 | Join the Apple Developer Program | developer.apple.com/programs | US$99 a year | Also needed for TestFlight (`docs/TESTFLIGHT.md`). |
| 2 | Create a Google Play developer account | play.google.com/console | US$25 once | Identity check can take days. |
| 3 | Pick the final bundle id / application id | `docs/TESTFLIGHT.md` step 2 | free | `com.pulse.pulse` is a placeholder. Products belong to the app, so do this first. |
| 4 | Sign the **Paid Apps agreement** and add a bank account and tax forms | App Store Connect > Business | free | Products can't be sold, or even fetched in sandbox, until it shows Active. |
| 5 | Enrol in the **App Store Small Business Program** | developer.apple.com/app-store/small-business-program | free | Apple's commission becomes 15% instead of 30%. Enrol before the first sale. |
| 6 | Set up the **Play payments profile** (merchant account) | Play Console > Settings > Payments profile | free | Needed before any paid product can be created. |
| 7 | Create the app in App Store Connect | App Store Connect > Apps > + | free | Same bundle id as step 3. |
| 8 | Upload a first store build to a Play **internal** test track | Play Console > Testing > Internal testing | free | Play only lets you create subscriptions once an app with the billing permission is uploaded. Build it as in section 4. |
| 9 | Create the products (section 2) in both stores | both consoles | free | Ids must match the code exactly; a test checks this page against the code. |
| 10 | Add **sandbox testers** | App Store Connect > Users and Access > Sandbox | free | Use new email addresses that are not anyone's Apple ID. |
| 11 | Add **licence testers** | Play Console > Settings > License testing | free | Their Google accounts buy test subscriptions that renew every few minutes and are never charged. |
| 12 | Start a Play **closed testing** track | Play Console > Testing > Closed testing | free | New personal accounts need a closed test (Google currently asks for at least 12 testers for 14 days) before production access. Start it early. |
| 13 | Hand over the keys (section 3) | GitHub repo secrets / `deploy/app.defines.json` | free | Never paste keys into chat. |
| 14 | Switch on (section 5) | | | Each release step needs the owner's yes. |

## 2. Products to create

Copied from `lib/core/billing/products.dart`. A product id can **never be reused**, even after deleting it, so
check spelling before saving. Prices: **price to be decided** (the owner hasn't picked them; nothing in the code
or this page holds a price).

| Store field | Yearly | Monthly |
|---|---|---|
| Product id (both stores) | `pulse_pro_yearly` | `pulse_pro_monthly` |
| Apple subscription group (reference name) | `Pulse Pro` | `Pulse Pro` |
| Apple group level | 1 (same level: switching is a crossgrade) | 1 |
| Google Play | its own subscription, one auto-renewing base plan | its own subscription, one auto-renewing base plan |
| Renews every | 1 year | 1 month |
| Introductory offer | 7 days free, new subscribers only (Apple: introductory offer, free trial, 1 week; Play: offer on the base plan, "new customer acquisition", free phase 7 days) | none |
| Display name | Pulse Pro Yearly | Pulse Pro Monthly |
| UAE price (AED) | price to be decided | price to be decided |
| India price (INR) | price to be decided | price to be decided |
| Other countries | price to be decided (or not offered) | price to be decided |

The app shows whatever price and currency the store sends (`PlusOffer.priceLabel`); it never types a price in.
Changing an id later is a change to `products.dart` only, plus new store products.

The local test file `ios/Runner/Pulse.storekit` uses made-up prices of 149.99 and 19.99 in the UAE storefront,
marked PLACEHOLDER in the file. They exist only so the simulator has something to show, are not a decision, and
never ship (section 6).

## 3. Keys to hand over

| What | Used by | How to hand it over | When |
|---|---|---|---|
| Play licence public key | Android purchase signature check (#653) | Play Console > Monetization setup > Licensing: copy the base64 key; it is public and ships in the app as the dart-define `PLAY_LICENSE_PUBLIC_KEY` (add it to `deploy/app.defines.json` or pass `--dart-define=PLAY_LICENSE_PUBLIC_KEY=...`) | before the first Android store build |
| App Store Connect API key (optional) | later server-side purchase checks | repo secrets, see `docs/billing/VERIFICATION.md` | later |
| Google Cloud service account (optional) | later server-side purchase checks (Google Play Developer API) | repo secret, see `docs/billing/VERIFICATION.md` | later |

`docs/billing/VERIFICATION.md` (written with #653) has the exact permissions for the two optional keys. No key is
needed for any test on this page.

## 4. Build a store build

Add `--dart-define=PULSE_BILLING=store` to the usual build command, and nothing else changes:

```sh
flutter build apk --release --dart-define-from-file=deploy/app.defines.json --dart-define=PULSE_BILLING=store
flutter build ipa --release --dart-define-from-file=deploy/app.defines.json --dart-define=PULSE_BILLING=store
```

Without the define the build is the beta (mock billing). The define can't be turned on at run time.

**Never put a beta (mock) build on the public App Store or Play Store.** Its test checkout unlocks Pro for free,
which breaks the stores' rule that digital features are sold only through their billing.

## 5. Switch-on checklist

Each line that releases, uploads or changes a store needs the owner's yes at that step.

| # | Check | Owner's yes needed |
|---|---|---|
| 1 | Section 1 done; Paid Apps agreement Active; payments profile done | |
| 2 | Products created with the ids in section 2 (`flutter test test/billing/products_match_test.dart` passes) | |
| 3 | Prices chosen and entered for UAE and India | yes |
| 4 | Store build (section 4) uploaded to TestFlight and the Play internal track | yes |
| 5 | Sandbox test on an iPhone: buy yearly with the free week, buy monthly, restore after reinstall, cancel in Settings | |
| 6 | Licence-tester test on an Android phone: same list, plus a renewal and a pending payment | |
| 7 | Paywall shows the right price, the free-week sentence, Restore, Manage subscription, privacy policy and terms | |
| 8 | Privacy policy and terms URLs are live (#656) | yes |
| 9 | App Review / Play review notes say how to reach the paywall | yes |
| 10 | Release to the public (App Store submission, Play production) | yes |

## 6. Switch-off and rollback

| Situation | What to do |
|---|---|
| A bug in the store build | Ship a fixed **store** build. Subscriptions keep working; people keep Pro through the store and the on-phone cache (#651). |
| Stop selling for a while | Remove the products from sale in both consoles (Apple: Cleared for Sale off; Play: deactivate the base plans). Existing subscribers keep what they paid for. |
| Back to the beta (mock) build | Only for sideloaded and TestFlight testers, never the public stores (section 4). A mock build does not read store purchases, so a paying subscriber would see Pro only if the beta flag is set. Pause sales first. |

The tester build (`ios-latest`, `android-latest`) is never moved by any billing work or workflow.

## 7. Tests

| Test | Runs where | Proves |
|---|---|---|
| `test/billing/` with the fake store (`test/billing/support/fake_store.dart`) | every pull request, Linux | every purchase, restore, cache, verification and lifecycle case in #650 to #654; the beta never touches the store |
| `test/billing/products_match_test.dart` | every pull request, Linux | ids in `products.dart`, `Pulse.storekit` and this page match; the StoreKit file is never in the app target; the test scheme is the shipping scheme plus the StoreKit file |
| `.github/workflows/ios-billing.yml` (`StoreKitBillingTests` in `ios/RunnerTests/RunnerTests.swift`) | iPhone simulator, on billing pull requests and by hand | see "iOS StoreKit test" below |
| `.github/workflows/billing-upgrade.yml` | Android emulator, on billing pull requests and by hand | the branch's release APK installs over the current tester build (`android-latest`), keeps every data file, the same encrypted database (same file and key salt) and the beta Plus flag, and starts without an error screen; then a store build installs over that and starts. It can't read rows inside the encrypted database |

### iOS StoreKit test

- `ios/Runner/Pulse.storekit` is a local StoreKit configuration: one group, both products, the free week, placeholder
  prices. It is **not** in the Xcode project, so it is never copied into the app.
- `ios/Runner.xcodeproj/xcshareddata/xcschemes/RunnerBilling.xcscheme` is a copy of the shipping scheme `Runner` that
  points at the file (`StoreKitConfigurationFileReference`, path relative to `Runner.xcodeproj`). `flutter build`
  and `flutter run` still use `Runner`. In Xcode, pick the RunnerBilling scheme and press Run to try purchases on a
  simulator with no account.
- Xcode applies a scheme's StoreKit file only when Xcode itself launches the app. `flutter test` and `flutter run`
  launch through `simctl`, which never applies it, even right after an `xcodebuild` run with the RunnerBilling
  scheme (seen in CI on the iOS 26.2 simulator, #698). So CI tests StoreKit natively: `StoreKitBillingTests` in
  `ios/RunnerTests/RunnerTests.swift` loads the file itself with `SKTestSession(contentsOf:)`, turns off dialogs so
  purchases confirm themselves, and runs only when the test runner has `PULSE_STOREKIT_TESTS=1` (the capture-intent
  tests that share the target are unaffected).
- Every case prints a `PROOF ... PASS` line and the workflow fails unless all of them are there. It never passes by
  skipping.
- `integration_test/billing_storekit_test.dart` drives the Flutter paywall itself; run it from Xcode on a Mac with the
  RunnerBilling scheme.

| Covered by the iOS workflow | Not covered yet, and why |
|---|---|
| Both products load from StoreKit as auto-renewing subscriptions in one group, with the free week on yearly and eligibility before and after it is used | The Flutter paywall tapping through a real App Store sheet: only an Xcode-launched run gets the StoreKit file |
| Buying yearly starts the free week, gives a verified transaction and an active entitlement | Sandbox purchases on a device: need an Apple Developer account |
| Ask to Buy stays pending and unlocks nothing | iOS app-over-app upgrade (only Android has an upgrade workflow) |
| Expiry ends the entitlement; a refund revokes it; switching monthly to yearly keeps monthly until it renews into yearly (same level in one group, as Apple recommends) | |
| An unsigned store-mode release build compiles, and holds no `.storekit` file | |

## 8. What can't be tested until the store accounts exist

| Can't test yet | Why | First chance |
|---|---|---|
| Apple sandbox purchases on a real iPhone | needs products in App Store Connect and an active Paid Apps agreement | after section 1 step 10 |
| Google Play purchases of any kind | Play Billing has no local stand-in; needs an app on a Play test track and licence testers | after section 1 step 11 |
| Real prices, currencies and tax in each country | prices aren't chosen; the store sets the final amounts | after section 5 step 3 |
| Store server notifications (renewals, refunds, billing problems arriving at a server) | needs the stores' notification setup and the server check (#653) | after the optional keys in section 3 |
| Real refunds and revocations | only the stores can issue them | sandbox / licence testers |
| Family Sharing, Ask to Buy, promo codes | need real accounts | sandbox |
| The Play free-week offer and its eligibility | defined only in Play Console | licence testers |
