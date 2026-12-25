#!/usr/bin/env bash
# Checks the defines that release builds are made with
# (deploy/app.defines.json). Asserts presence and shape only; never prints a
# value.
#
# - LOGO_DEV_KEY: the publishable Logo.dev key, or shop logos can never show
#   and the Settings switch stays hidden.
# - CONFIG_PUBLIC_KEY: the base64 Ed25519 public key that config, content
#   packs and the shared merchant map must be signed with
#   (docs/SIGNED_CONTENT.md). Without it release builds run on the bundled
#   copies only. Missing is a warning until REQUIRE_CONFIG_PUBLIC_KEY is 1;
#   present but malformed is always an error.
set -euo pipefail
python3 - <<'PY'
import base64, binascii, json, os, sys

# Change '0' to '1' to make a missing CONFIG_PUBLIC_KEY fail the check.
require_config_key = os.environ.get('REQUIRE_CONFIG_PUBLIC_KEY', '0') == '1'

with open('deploy/app.defines.json') as f:
    defines = json.load(f)

key = defines.get('LOGO_DEV_KEY', '')
if not key:
    sys.exit('::error::LOGO_DEV_KEY missing from deploy/app.defines.json; release logos would never load')
if not key.startswith('pk_'):
    sys.exit('::error::LOGO_DEV_KEY is not a publishable pk_ key; never ship a secret key')
print('Release defines OK: LOGO_DEV_KEY present (publishable).')

config_key = defines.get('CONFIG_PUBLIC_KEY', '')
if not config_key:
    message = ('CONFIG_PUBLIC_KEY missing from deploy/app.defines.json; release builds '
               'will use bundled config and packs only (docs/SIGNED_CONTENT.md)')
    if require_config_key:
        sys.exit('::error::' + message)
    print('::warning::' + message)
else:
    try:
        raw = base64.b64decode(config_key, validate=True)
    except (binascii.Error, ValueError):
        raw = b''
    if len(raw) != 32:
        sys.exit('::error::CONFIG_PUBLIC_KEY is not a base64 Ed25519 public key (32 bytes)')
    print('Release defines OK: CONFIG_PUBLIC_KEY present (Ed25519 public key).')
PY
