#!/usr/bin/env bash
# On a booted simulator ($1): previous build with its data, then the new
# build installed over it (no uninstall, no erase).
set -u
UDID=$1; PKG=com.pulse.pulse; OUT=upgrade-out; mkdir -p "$OUT"
run() { # logfile pattern seconds
  local data log pid
  data=$(xcrun simctl get_app_container "$UDID" "$PKG" data)
  log="$data/tmp/upgrade-log.txt"
  rm -f "$log"
  xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$PKG" > "${1%.txt}-console.txt" 2>&1 &
  pid=$!
  for _ in $(seq 1 "$3"); do grep -q "$2" "$log" 2>/dev/null && break; sleep 1; done
  cp "$log" "$1" 2>/dev/null || : > "$1"
  xcrun simctl io "$UDID" screenshot "${1%.txt}.png" >/dev/null 2>&1
  if ! grep -q "$2" "$1"; then
    echo "--- no answer after $3 s; last lines from the app"
    cat "$1"; tail -40 "${1%.txt}-console.txt"
    xcrun simctl spawn "$UDID" log show --last 5m --style compact \
      --predicate 'process == "Runner" AND (eventMessage CONTAINS "flutter" OR messageType >= 16)' 2>/dev/null | tail -60
  fi
  xcrun simctl terminate "$UDID" "$PKG" >/dev/null 2>&1
  kill "$pid" 2>/dev/null
}
xcrun simctl install "$UDID" old.app || exit 1
run "$OUT/seed.txt" "UPGRADE-SEED \(DONE\|FAILED\)" 300
cat "$OUT/seed.txt"
grep -q "UPGRADE-SEED DONE" "$OUT/seed.txt" || { echo "seeding the previous build failed"; exit 1; }
xcrun simctl install "$UDID" new.app || { echo "the new build does not install over the old one"; exit 1; }
run "$OUT/check.txt" "UPGRADE-CHECK RESULT" 300
cat "$OUT/check.txt"
grep -q "UPGRADE-CHECK RESULT PASS" "$OUT/check.txt"
