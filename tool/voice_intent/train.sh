#!/bin/sh
# Rebuilds assets/voice_intent/intent.bin from the phrase lists. Needs
# python3 with numpy and scipy, and flutter. Same output every run.
set -e
cd "$(dirname "$0")/../.."
W=${VOICE_WORK:-$(mktemp -d)}
python3 tool/voice_intent/export_lexicon.py
dart format lib/core/engine/voice_lexicon.dart >/dev/null 2>&1 || true
python3 tool/voice_intent/gen.py "$W/train.jsonl" "${PER_LINE:-60}" 1
VOICE_SENTENCES="$W/train.jsonl" VOICE_FEATURES="$W/train.feat" flutter test tool/voice_intent/featurize_test.dart 2>&1 | grep -E "sentences|Error|error|failed" 
python3 tool/voice_intent/train.py "$W/train.jsonl" "$W/train.feat" --out assets/voice_intent/intent.bin "$@"
