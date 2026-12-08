#!/usr/bin/env bash
# Plays recorded payment sentences into the iPhone simulator's microphone
# when the app's test asks for one: integration_test/voice_e2e_test.dart
# prints "PULSE_PLAY <clip>" and this follows the test's log. The Mac's
# default output and input are a BlackHole virtual cable, so what afplay
# plays is what the simulator's microphone hears.
# Usage: tool/voice_e2e_player.sh <test log> <seconds>
set -uo pipefail
LOG=$1; SECS=${2:-1500}
CLIPS="$(cd "$(dirname "$0")/.." && pwd)/test/voice/clips/e2e"
touch "$LOG"
echo "player: following $LOG, clips in $CLIPS"
timeout "$SECS" tail -n 0 -F "$LOG" 2>/dev/null | while IFS= read -r line; do
  case "$line" in
    *PULSE_PLAY\ *)
      clip=$(echo "$line" | sed -E 's/.*PULSE_PLAY ([a-z0-9_]+).*/\1/')
      echo "PLAY $clip at $(date +%T)"
      afplay "$CLIPS/$clip.wav" && echo "played $clip" || echo "afplay failed for $clip"
      ;;
  esac
done
