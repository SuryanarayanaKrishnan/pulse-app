#!/usr/bin/env bash
# Plays recorded payment sentences into the iPhone simulator's microphone
# when the app asks for one (integration_test/voice_e2e_test.dart writes
# tmp/pulse_play_<clip> in the app's container). The Mac's default output and
# input are a BlackHole virtual cable, so what afplay plays is what the
# simulator's microphone hears.
# Usage: tool/voice_e2e_player.sh <udid> <bundle id> <seconds>
set -uo pipefail
UDID=$1; BUNDLE=$2; SECS=${3:-600}
CLIPS="$(cd "$(dirname "$0")/.." && pwd)/test/voice/clips/e2e"
end=$((SECONDS + SECS))
while [ $SECONDS -lt $end ]; do
  DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data 2>/dev/null || true)
  if [ -n "$DATA" ]; then
    for m in "$DATA"/tmp/pulse_play_*; do
      [ -e "$m" ] || continue
      clip=$(basename "$m" | sed 's/^pulse_play_//')
      rm -f "$m"
      echo "PLAY $clip at $(date +%T)"
      afplay "$CLIPS/$clip.wav" || echo "afplay failed for $clip"
    done
  fi
  sleep 0.3
done
