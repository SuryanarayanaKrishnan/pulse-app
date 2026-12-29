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

paid() { # AED amount, seconds: is that email a payment yet?
  wait_count "DONE ok=true amounts=.*$1" 1 "$2"
}
SENT=0
mail() { SENT=$((SENT+1)); adb shell setprop debug.livemail.n $SENT; }

mail; post one
paid 101 60 && ok "an alert with Pulse in the background" || bad "no read after an alert in the background"
sleep 20 # Lets that alert's own second looks finish.
OLD=$(adb shell pidof "$PKG" | tr -d '\r')
adb shell run-as "$PKG" kill -9 $OLD
sleep 5
NOW=$(adb shell pidof "$PKG" | tr -d '\r')
[ -n "$OLD" ] && [ "$NOW" != "$OLD" ] && ok "Pulse was closed (process $OLD gone, now '${NOW:-none}')" || bad "Pulse was not closed"
[ "$(count "amounts=.*102")" = 0 ] || bad "102 arrived before it was sent"
mail; post two
paid 102 60 && ok "an alert after the phone closed Pulse" || bad "no read after Pulse was closed"
sleep 20
BEFORE=$(count "DONE ok=true")
for i in a b c d; do mail; post "burst$i"; done
paid 106 60 || bad "an email of the burst is missing"
sleep 20
N=$(( $(count "DONE ok=true") - BEFORE )); [ "$N" -ge 1 ] && [ "$N" -le 4 ] && ok "four alerts at once: $N checks" || bad "burst made $N checks"
LAST=$(log | grep "DONE" | tail -1); echo "$LAST"
echo "$LAST" | grep -q "amounts=\[101, 102, 103, 104, 105, 106\]" && ok "each new email is one payment" || bad "payments"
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
    d = re.search(r'DONE ok=true amounts=\[(.*?)\]', l)
    if d: done.append((t, d[1].split(', ')))
for name, aed in [('one', '101'), ('two', '102'), ('burstd', '106')]:
    at = [t for t, a in done if aed in a]
    if name in posted and at:
        print(f'DELAY {name}: {at[0]-posted[name]:.1f} s from alert to payment (debug build, emulator)')
PY
[ $FAIL = 0 ] || log | tail -80
exit $FAIL
