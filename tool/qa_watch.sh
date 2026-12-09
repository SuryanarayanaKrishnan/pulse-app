#!/usr/bin/env bash
# Records proof for the on-simulator QA suite (integration_test/journeys_test.dart).
# The test drops marker files in the app's tmp/qa folder; this script, running
# on the Mac beside it, acts on each one and removes it:
#   shot__<name>       screenshot -> <out>/shots/<name>.png
#   clipstart__<name>  start a video -> <out>/clips/<name>.mp4
#   clipstop__<name>   stop the video
# Usage: tool/qa_watch.sh <udid> <bundle id> <out dir>
set -uo pipefail
UDID=$1; BUNDLE=$2; OUT=$3
mkdir -p "$OUT/shots" "$OUT/clips"
REC=""
GRANTED=""
stop_rec() {
  if [ -n "$REC" ]; then
    kill -INT "$REC" 2>/dev/null || true
    wait "$REC" 2>/dev/null || true
    REC=""
  fi
}
trap 'stop_rec; exit 0' INT TERM
echo "$(date +%T) watching $BUNDLE on $UDID"
while true; do
  DATA=$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data 2>/dev/null || true)
  # Once the app is installed: notifications allowed (a system alert the
  # test cannot tap would otherwise cover the screen).
  if [ -n "$DATA" ] && [ -z "$GRANTED" ] && command -v applesimutils >/dev/null; then
    applesimutils --byId "$UDID" --bundle "$BUNDLE" --setPermissions "notifications=YES" >/dev/null 2>&1 \
      && echo "$(date +%T) notifications allowed" || echo "$(date +%T) could not pre-allow notifications"
    GRANTED=1
  fi
  # path_provider's temporary folder on iOS is Library/Caches, not tmp.
  Q=""
  for d in "$DATA/Library/Caches/qa" "$DATA/tmp/qa"; do [ -n "$DATA" ] && [ -d "$d" ] && Q="$d"; done
  if [ -n "$Q" ]; then
    for m in $(ls -1tr "$Q" 2>/dev/null); do
      f="$Q/$m"
      case "$m" in
        shot__*)
          xcrun simctl io "$UDID" screenshot "$OUT/shots/${m#shot__}.png" >/dev/null 2>&1 \
            || echo "screenshot failed: $m"
          ;;
        clipstart__*)
          stop_rec
          name=${m#clipstart__}
          xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$OUT/clips/$name.mp4" >/dev/null 2>&1 &
          REC=$!
          echo "$(date +%T) recording $name"
          ;;
        clipstop__*)
          stop_rec
          echo "$(date +%T) stopped ${m#clipstop__}"
          ;;
      esac
      rm -f "$f"
    done
  fi
  sleep 0.2
done
