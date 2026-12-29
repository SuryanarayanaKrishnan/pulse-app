#!/usr/bin/env bash
# Inside the emulator: previous build with its data, then the new build
# installed over it (no uninstall, no clearing).
set -u
PKG=com.pulse.pulse; OUT=upgrade-out; mkdir -p "$OUT"
start() { adb shell am start -W -n "$PKG/.MainActivity" >/dev/null; }
wait_for() { # pattern seconds logfile
  for _ in $(seq 1 "$2"); do
    adb logcat -d -s flutter:V > "$3" 2>/dev/null
    grep -q "$1" "$3" && return 0; sleep 1
  done; return 1
}
adb install old.apk || exit 1
adb logcat -c; start
if ! wait_for "UPGRADE-SEED \(DONE\|FAILED\)" 180 "$OUT/seed.txt" || ! grep -q "UPGRADE-SEED DONE" "$OUT/seed.txt"; then
  echo "seeding the previous build failed"; tail -60 "$OUT/seed.txt"; exit 1
fi
grep "UPGRADE-SEED" "$OUT/seed.txt"
adb exec-out screencap -p > "$OUT/before.png"
adb shell am force-stop "$PKG"
adb install -r new.apk || { echo "the new build does not install over the old one"; exit 1; }
adb logcat -c; start
wait_for "UPGRADE-CHECK RESULT" 180 "$OUT/check.txt"
adb exec-out screencap -p > "$OUT/after.png"
grep "UPGRADE-CHECK" "$OUT/check.txt" || tail -60 "$OUT/check.txt"
grep -q "UPGRADE-CHECK RESULT PASS" "$OUT/check.txt"
