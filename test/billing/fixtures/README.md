# Billing verification fixtures (#653): TEST ONLY

Nothing here is a real key, receipt or purchase.

* `apple/*.json`: hand-built StoreKit 2 transaction payloads
  (`JWSTransactionDecodedPayload` field names). The tests wrap them in an
  unsigned compact JWS (`ES256` header with a dummy `x5c`); Apple's
  signature is checked by StoreKit on the phone, not by these tests.
* `play/*.json` and `*.sig`: Google Play purchase JSON signed with
  SHA1withRSA by throwaway keys. Only the PUBLIC keys are kept
  (`TEST_ONLY_*_public_key.b64`); the private keys were deleted when the
  fixtures were made. Regenerate everything with
  `bash test/billing/fixtures/make_play_fixtures.sh`.
