#!/usr/bin/env bash
# On a booted simulator ($1): previous build with its data, then the new
# build installed over it (no uninstall, no erase).
set -u
UDID=$1; PKG=com.pulse.pulse; OUT=upgrade-out; mkdir -p "$OUT"
run() { # logfile pattern seconds
  xcrun simctl launch --console-pty --terminate-running-process "$UDID" "$PKG" > "$1" 2>&1 &
  local pid=$!
  for _ in $(seq 1 "$3"); do grep -q "$2" "$1" && break; sleep 1; done
  xcrun simctl io "$UDID" screenshot "${1%.txt}.png" >/dev/null 2>&1
  xcrun simctl terminate "$UDID" "$PKG" >/dev/null 2>&1
  kill "$pid" 2>/dev/null
}
xcrun simctl install "$UDID" old.app || exit 1
run "$OUT/seed.txt" "UPGRADE-SEED \(DONE\|FAILED\)" 180
grep -q "UPGRADE-SEED DONE" "$OUT/seed.txt" || { echo "seeding the previous build failed"; tail -60 "$OUT/seed.txt"; exit 1; }
grep "UPGRADE-SEED" "$OUT/seed.txt"
xcrun simctl install "$UDID" new.app || { echo "the new build does not install over the old one"; exit 1; }
run "$OUT/check.txt" "UPGRADE-CHECK RESULT" 180
grep "UPGRADE-CHECK" "$OUT/check.txt" || tail -60 "$OUT/check.txt"
grep -q "UPGRADE-CHECK RESULT PASS" "$OUT/check.txt"
