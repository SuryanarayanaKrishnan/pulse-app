#!/usr/bin/env bash
# Regenerates the Google Play verification fixtures (#653).
#
# TEST ONLY. Makes throwaway RSA keys in a temporary folder, signs each
# fixture JSON with SHA1withRSA (what Google Play uses), writes the PUBLIC
# keys and the signatures here, then deletes the private keys. No private
# key is ever written to the repo. These keys have nothing to do with the
# real Play licence key, which comes from Play Console.
#
# Run from the repo root: bash test/billing/fixtures/make_play_fixtures.sh
set -euo pipefail
dir="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$tmp/test.pem" 2>/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$tmp/other.pem" 2>/dev/null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:1024 -out "$tmp/short.pem" 2>/dev/null

pub() { openssl pkey -in "$1" -pubout -outform DER | base64 -w0; }
pub "$tmp/test.pem" > "$dir/TEST_ONLY_play_public_key.b64"
pub "$tmp/other.pem" > "$dir/TEST_ONLY_other_public_key.b64"
pub "$tmp/short.pem" > "$dir/TEST_ONLY_1024bit_public_key.b64"

# Each JSON is written without a trailing newline: the signature covers the
# exact bytes, as Play's originalJson does.
write() { printf '%s' "$2" > "$dir/play/$1.json"; }
T=1766448000000 # 2025-12-23T00:00:00Z
write valid_yearly '{"orderId":"GPA.0000-0000-0000-00001","packageName":"com.pulse.pulse","productId":"pulse_plus_yearly","purchaseTime":'$T',"purchaseState":0,"purchaseToken":"test-token-yearly","quantity":1,"autoRenewing":true,"acknowledged":false}'
write valid_monthly_cancelled '{"orderId":"GPA.0000-0000-0000-00002..3","packageName":"com.pulse.pulse","productId":"pulse_plus_monthly","purchaseTime":'$T',"purchaseState":0,"purchaseToken":"test-token-monthly","quantity":1,"autoRenewing":false,"acknowledged":true}'
write product_ids_array '{"orderId":"GPA.0000-0000-0000-00003","packageName":"com.pulse.pulse","productIds":["pulse_plus_yearly"],"purchaseTime":'$T',"purchaseState":0,"purchaseToken":"test-token-array","quantity":1,"autoRenewing":true,"acknowledged":false}'
write wrong_package '{"orderId":"GPA.0000-0000-0000-00004","packageName":"com.example.other","productId":"pulse_plus_yearly","purchaseTime":'$T',"purchaseState":0,"purchaseToken":"test-token-other-app","quantity":1,"autoRenewing":true,"acknowledged":false}'
write unknown_product '{"orderId":"GPA.0000-0000-0000-00005","packageName":"com.pulse.pulse","productId":"pulse_plus_lifetime","purchaseTime":'$T',"purchaseState":0,"purchaseToken":"test-token-unknown","quantity":1,"autoRenewing":false,"acknowledged":false}'
write pending '{"packageName":"com.pulse.pulse","productId":"pulse_plus_yearly","purchaseTime":'$T',"purchaseState":4,"purchaseToken":"test-token-pending","quantity":1,"autoRenewing":true,"acknowledged":false}'
write refunded_state '{"orderId":"GPA.0000-0000-0000-00007","packageName":"com.pulse.pulse","productId":"pulse_plus_yearly","purchaseTime":'$T',"purchaseState":2,"purchaseToken":"test-token-refunded","quantity":1,"autoRenewing":false,"acknowledged":true}'
write no_token '{"orderId":"GPA.0000-0000-0000-00008","packageName":"com.pulse.pulse","productId":"pulse_plus_yearly","purchaseTime":'$T',"purchaseState":0,"quantity":1,"autoRenewing":true,"acknowledged":false}'
write not_an_object '["com.pulse.pulse","pulse_plus_yearly"]'

for f in "$dir"/play/*.json; do
  openssl dgst -sha1 -sign "$tmp/test.pem" "$f" | base64 -w0 > "${f%.json}.sig"
done
# The valid yearly purchase signed by a key that isn't the app's.
openssl dgst -sha1 -sign "$tmp/other.pem" "$dir/play/valid_yearly.json" | base64 -w0 > "$dir/play/valid_yearly.other_key.sig"
# Signed with SHA-256 instead of SHA-1 (right key, wrong digest).
openssl dgst -sha256 -sign "$tmp/test.pem" "$dir/play/valid_yearly.json" | base64 -w0 > "$dir/play/valid_yearly.sha256.sig"
echo "Fixtures written to $dir"
