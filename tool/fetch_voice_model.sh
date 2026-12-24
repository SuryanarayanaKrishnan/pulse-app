#!/usr/bin/env bash
# Puts Pulse's on-device speech model into assets/voice/ before a build.
# Zipformer transducer trained on GigaSpeech (k2-fsa/icefall, Apache-2.0),
# int8 export published by sherpa-onnx. tokens.txt and bpe.vocab are kept in
# git; the three model files (about 73 MB) are downloaded and checked here.
# Works with macOS's bash 3.2. Usage: tool/fetch_voice_model.sh [cache_dir]
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=sherpa-onnx-zipformer-gigaspeech-2023-12-12
# Original upstream archive (its encoder no longer matches the pin below):
#   https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/$NAME.tar.bz2
BASE=${VOICE_MODEL_BASE:-https://github.com/SuryanarayanaKrishnan/pulse-app/raw/assets/voice-model}
CACHE=${1:-${RUNNER_TEMP:-/tmp}/voice-model-cache}
OUT=assets/voice
mkdir -p "$CACHE" "$OUT"
# file  source-in-archive  sha256
FILES="encoder.int8.onnx encoder-epoch-30-avg-1.int8.onnx d3eff4b1bd747bd781a47966795988539227d05638524b0313f26d3a166962d7
decoder.int8.onnx decoder-epoch-30-avg-1.int8.onnx 2b0580feb757696fa929922670b7126aaee609630349a1809fd5a2aee926d56e
joiner.int8.onnx joiner-epoch-30-avg-1.int8.onnx 80160e45cca71dd52f6b0a6d3d12be18126f5308b2d4ba03f001300fea377c64"
sum256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
ok() { [ -f "$1" ] && [ "$(sum256 "$1")" = "$2" ]; }
need=0
while read -r f src sum; do ok "$CACHE/$f" "$sum" || need=1; done <<< "$FILES"
if [ $need = 1 ]; then
  # The upstream archive replaced its encoder on 2026-12-23, so the tested
  # files are served from this repo's assets/voice-model branch (Apache-2.0,
  # see NOTICE.md there). The fingerprints below are unchanged.
  echo "Downloading $NAME from $BASE"
  while read -r f src sum; do
    for i in 1 2 3 4; do
      if curl -fsSL -o "$CACHE/$f.part" "$BASE/$f"; then mv -f "$CACHE/$f.part" "$CACHE/$f"; break; fi
      echo "retry $i for $f"; sleep $((i * 5))
    done
  done <<< "$FILES"
fi
while read -r f src sum; do
  ok "$CACHE/$f" "$sum" || { echo "checksum failed: $f"; exit 1; }
  cp -f "$CACHE/$f" "$OUT/$f"
done <<< "$FILES"
ls -la "$OUT"
