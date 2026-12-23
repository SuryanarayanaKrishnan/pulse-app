# Plus entitlement (beta: mock billing)

Free: budgeting, card tracking, everyday card advice, default stacking combos (works with no cards).
Plus: niche card intel (items with `tier: plus` in `assets/catalog/combos.json`) and every LLM feature.

- `lib/core/entitlement/entitlement.dart`: `EntitlementService` is the only billing seam. The beta
  `MockEntitlementService` stores a flag in shared preferences. No payment, no SDK.
- Gate a feature with `ref.watch(canUseProvider(PlusFeature.aiSummaries))`, or `requirePlus(context, ref, feature, onAllowed)`
  to open the paywall when locked. Any LLM call must check this before it runs.
- Screens: `/plus` (paywall) and `/plus/billing` (mock checkout), Settings > Plan > Pulse Plus.
- Combos bundle comes from the backend: `python scripts/export_app_combos.py ../pulse-app/assets/catalog/combos.json`.

## Real billing (built, off by default, #648)
- Switch: `lib/core/billing/billing_config.dart`. A build made without `--dart-define=PULSE_BILLING=store` uses
  `MockEntitlementService` and the test checkout exactly as above. Only a store build uses `StoreEntitlementService`
  (`lib/core/billing/store_entitlement_service.dart`, official `in_app_purchase` plugin, no paid service). The store
  plugin is never created in a beta build (on Android creating it opens the billing connection).
- Product ids: `lib/core/billing/products.dart` (placeholders until created in App Store Connect and Play Console).
- Offers for the paywall: `plusOffersProvider`. Beta: `plusOffers`; store: the store's products with the store's own
  localised price (`PlusOffer.priceLabel`), never a typed-in amount.
- `EntitlementService` also has `restore()`, `offers()` and a `changes` stream (purchases that finish later, renewals,
  expiry). Tests swap the store with `storePlatformProvider` and `test/billing/support/fake_store.dart`.
- Still to build on top: purchase flow (#650), offline/reinstall cache (#651), paywall with store prices (#652),
  verification (#653), lifecycle (#654), StoreKit test setup (#655), store runbook `docs/BILLING.md` (#657).
- Later: move `plus` item bodies to the server so the bundle only ships free items (see pulse `docs/ENTITLEMENT.md`).
