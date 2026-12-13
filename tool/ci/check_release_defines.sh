#!/usr/bin/env bash
# Release builds must carry the publishable Logo.dev key, or shop logos can
# never show and the Settings switch stays hidden. Assert presence and shape
# only; never print the value.
set -euo pipefail
python3 - <<'PY'
import json, sys
with open('deploy/app.defines.json') as f:
    defines = json.load(f)
key = defines.get('LOGO_DEV_KEY', '')
if not key:
    sys.exit('::error::LOGO_DEV_KEY missing from deploy/app.defines.json; release logos would never load')
if not key.startswith('pk_'):
    sys.exit('::error::LOGO_DEV_KEY is not a publishable pk_ key; never ship a secret key')
print('Release defines OK: LOGO_DEV_KEY present (publishable).')
PY
