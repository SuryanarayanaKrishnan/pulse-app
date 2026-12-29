# Signed downloads: config, content packs and the shared merchant map

Pulse can update three kinds of reference content without an app build:

| Download | Endpoint | Used for |
|---|---|---|
| Remote config | `GET /v1/config` | Feature flags, rollouts, kill switches, tunable values |
| Content packs | `GET /v1/packs`, `GET /v1/packs/<name>` | Tips, walkthrough text, capture setup links, source status, `parser_rules` (extra bank wordings) |
| Shared merchant map | `GET /v1/merchant-map` | Default categories for common merchants |

Each one ships with a bundled copy in `assets/`, so the app always works offline and with no backend.

## What the app accepts

Code: `lib/core/remote_config/signed_content.dart` (`SignedContentVerifier`, `SignedContentMode`).

| Build | Mode | Accepts |
|---|---|---|
| Release (`flutter build ... --release`) | `builtInKeyOnly`, always | Only downloads signed by the Ed25519 public key built into the app (`--dart-define=CONFIG_PUBLIC_KEY=<base64>`). A key sent in the response is ignored. |
| Release with no `CONFIG_PUBLIC_KEY` | `builtInKeyOnly` | Nothing downloaded. The app does not even ask and runs on the bundled copies. |
| Debug, profile, tests | `builtInKeyOnly` by default | Same as release. |
| Debug, profile, tests with `--dart-define=ALLOW_UNSIGNED_CONTENT=true` | `development` | The built-in key if set, else a key remembered from the first response, else unsigned content. For a local backend that does not sign yet. Ignored in release builds. |

More rules, in every mode:

- A saved download is checked again on every start. The signature is saved next to it (`remote_config.cached_sig`, `pack.<name>.sig`, `learning.map.refreshed.sig`). A saved copy without a valid signature for the built-in key is skipped and the bundled copy is used instead. This covers copies saved by earlier builds: they are ignored, not deleted, and nothing the person entered is affected.
- A content pack is taken only if its own `version` is newer than the copy in use and not above the list's `max_version`.
- `parser_rules` also has to pass two checks before it is saved (`lib/core/packs/parser_rules.dart`):
  - Limits on every expression: length (600 characters for `sms`, 400 for `ignore`, 120 for an `ignore` sender), group nesting (4 deep), repeat counts (200), at most 8 open-ended repeats, no repeat applied to something that already repeats (such as `(a+)+`), no back references. Expressions over the limits are skipped whenever a pack is read, bundled or downloaded. Lists are cut at 500 `sms`, 300 `ignore`, 500 `senders` and 500 `email_domains` entries.
  - A time check: every expression is run over long, repetitive sample texts in a separate isolate. If they do not all finish within 4 seconds, the pack is not used. Parsing on the phone never waits on this check.

## Envelope format

Every signed response is:

```json
{"payload": { ... }, "signature": "<base64, 64 bytes>"}
```

- `signature` is an Ed25519 signature over the UTF-8 bytes of the canonical JSON of `payload`: keys sorted at every level, no spaces (separators `,` and `:`), non-ASCII characters written as they are (not `\u` escaped). The app's `canonicalJson` is the reference; a sample is in `test/remote_config/remote_config_test.dart`.
- A `public_key` field may still be present for older app builds; current builds ignore it.
- `/v1/merchant-map` returns the map (same shape as `assets/merchant_map.json`) as the `payload` of the same envelope. A bare map is accepted only in development mode.
- The pack list (`/v1/packs`) is itself an envelope whose payload is `{"packs": {"<name>": {"version", "max_version", "min_build", "rollout_pct", "killed"}}}`.

If the canonical form differs from the app's, the signature fails, the download is skipped and the bundled copy stays in use. Nothing breaks; the update just does not arrive.

## Owner step (backend), one time

1. Generate an Ed25519 key pair on a trusted machine, for example:
   ```
   openssl genpkey -algorithm ed25519 -out pulse-content-signing.pem
   openssl pkey -in pulse-content-signing.pem -pubout -outform DER | tail -c 32 | base64
   ```
   The second command prints the public key (base64 of the raw 32 bytes).
2. Keep the private key off the API server. Sign config, packs and the merchant map where they are prepared (a local script, or a CI job with the key in that job's secrets), and deploy the signed envelopes as files the API serves as they are.
3. Add the public key to `deploy/app.defines.json` as `"CONFIG_PUBLIC_KEY": "<base64>"`. The public key is not a secret.
4. Once release builds carry the key, make the CI check strict (below).

Until steps 1 to 3 are done, release builds use the bundled copies only. Updating the bundled copies with each app build keeps them current.

To replace the key: an app build holds one key, so ship a build with the new public key first, then switch signing to the new key once most people have updated. Phones on the old build keep their last download or the bundled copy in the meantime.

## CI check

`tool/ci/check_release_defines.sh` reads `deploy/app.defines.json` and runs in the `check` job of `ci.yml`.

- `CONFIG_PUBLIC_KEY` missing: a warning today, so CI and release builds keep working.
- `CONFIG_PUBLIC_KEY` present but not a base64 Ed25519 key (32 bytes): an error.
- To make a missing key an error, change the default in the script's `REQUIRE_CONFIG_PUBLIC_KEY` line from `'0'` to `'1'` (or set `REQUIRE_CONFIG_PUBLIC_KEY=1` in the step's environment).
