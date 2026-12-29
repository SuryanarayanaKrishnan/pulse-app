#!/bin/sh
# Rebuilds assets/voice_intent/intent.bin from the phrase lists and the
# hand-written sentences. Needs python3 with numpy and scipy, and flutter.
# Same output every run. LOSO=1 instead trains without each hand-written set
# in turn and leaves $VOICE_WORK/without_<set>.bin to score that set with
# (VOICE_MODEL=... VOICE_SET=... voice_intent_eval_test.dart).
set -e
cd "$(dirname "$0")/../.."
W=${VOICE_WORK:-$(mktemp -d)}
python3 tool/voice_intent/export_lexicon.py
dart format lib/core/engine/voice_lexicon.dart >/dev/null 2>&1 || true
python3 tool/voice_intent/gen.py "$W/train.jsonl" "${PER_LINE:-60}" 1
python3 tool/voice_intent/real.py "$W/train.jsonl" 30 1
VOICE_SENTENCES="$W/train.jsonl" VOICE_FEATURES="$W/train.feat" flutter test tool/voice_intent/featurize_test.dart 2>&1 | grep -E "sentences|Error|error|failed"
if [ -n "$LOSO" ]; then
  for s in ${LOSO_SETS:-h2 sealed_b h3 sealed_c sealed_d sealed_e sealed_f}; do
    python3 tool/voice_intent/train.py "$W/train.jsonl" "$W/train.feat" --without $s --score --out "$W/without_$s.bin" "$@"
  done
else
  python3 tool/voice_intent/train.py "$W/train.jsonl" "$W/train.feat" --out assets/voice_intent/intent.bin "$@"
fi
