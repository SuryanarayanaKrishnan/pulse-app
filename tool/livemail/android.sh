#!/usr/bin/env bash
# Inside the emulator. A debug build takes alerts from the shell as if a mail
# app had posted them, so `cmd notification post` can stand in for Gmail.
set -u
PKG=com.pulse.pulse; OUT=live-mail-out; mkdir -p "$OUT"; FAIL=0
LISTENER=$PKG/com.pulse.pulse.capture.PulseNotificationListener
log() { adb logcat -d -v epoch -s flutter:V PulseMailAlert:V LiveMailTest:V; }
count() { log | grep -c "$1"; }
wait_count() { # pattern wanted seconds
  for _ in $(seq 1 "$3"); do [ "$(count "$1")" -ge "$2" ] && return 0; sleep 1; done; return 1
}
ok() { echo "PASS $1"; }; bad() { echo "FAIL $1"; FAIL=1; }
post() {
  adb shell "log -t LiveMailTest POSTED $1; cmd notification post -t 'New email' $1 'ALERTWORDS AED 999.00 at NOWHERE'" >/dev/null
}
adb logcat -G 8M
adb install app.apk || exit 1
adb shell cmd notification allow_listener "$LISTENER"
adb logcat -c

post early; sleep 6
[ "$(count 'check queued')" = 0 ] && ok "no mailbox connected: an alert starts nothing" || bad "ran with no mailbox"

adb shell am start -W -n "$PKG/.MainActivity" >/dev/null
wait_count READY 1 90 || { bad "the app started"; log | tail -40; exit 1; }
adb shell input keyevent KEYCODE_HOME; sleep 3

post one
wait_count "DONE ok=true" 1 60 && ok "an alert with Pulse in the background" || bad "no read after an alert in the background"
adb shell am kill "$PKG"; sleep 3
post two
wait_count "DONE ok=true" 2 60 && ok "an alert after the phone closed Pulse" || bad "no read after Pulse was closed"
sleep 8
for i in a b c d; do post "burst$i"; done
sleep 25
N=$(count "DONE ok=true"); [ "$N" -ge 3 ] && [ "$N" -le 5 ] && ok "four alerts at once: $((N-2)) checks" || bad "burst made $((N-2)) checks"
LAST=$(log | grep "DONE" | tail -1); echo "$LAST"
echo "$LAST" | grep -q "amounts=\[101, 102, 103" && ok "each new email is one payment" || bad "payments"
log | grep -q "alertTextKept=true" && bad "alert text was kept" || ok "nothing the alert said was kept"
log > "$OUT/log.txt"
python3 - "$OUT/log.txt" <<'PY'
import re, sys
posted, done = {}, []
for l in open(sys.argv[1]):
    m = re.match(r'\s*(\d+\.\d+)', l)
    if not m: continue
    t = float(m[1])
    p = re.search(r'POSTED (\w+)', l)
    if p: posted[p[1]] = t
    if 'DONE ok=true' in l: done.append(t)
for i, name in enumerate(['one', 'two']):
    if name in posted and i < len(done):
        print(f'DELAY {name}: {done[i]-posted[name]:.1f} s from alert to payment (debug build, emulator)')
PY
[ $FAIL = 0 ] || log | tail -80
exit $FAIL
