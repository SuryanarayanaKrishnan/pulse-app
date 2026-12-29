# Release builds

What a release build (`flutter build ... --release`) does differently from a
debug build, and how a store build differs from a tester build.

## Console output

All app logging goes through Flutter's `debugPrint`. In a release build
`main()` calls `quietConsoleInRelease()` (`lib/core/log/release_logging.dart`),
which replaces `debugPrint` with a function that prints nothing, so the
device log of a shipped build shows nothing from the app. The background
task (backup and mail refresh) runs in its own isolate and does the same
first thing. Debug and profile builds print as before.

The voice recogniser logs how long a recording was, whether there was sound
and how many readings came back. The words it heard are printed in debug
builds only (`kDebugMode`), never in profile or release builds.

Bug reports are unaffected: their activity log (`lib/bugreport/bug_log.dart`)
is separate and redacted.

## Developer switches

These `--dart-define`s work in debug and profile builds only; a release build
ignores them whatever is passed (`Env.devOnly`):

| Define | What it does in a debug build |
|---|---|
| `DEV_SKIP_ONBOARDING=true` | Opens straight on the app, past onboarding, sign-in and connect |
| `DEV_AUTH=true` | Fetches a token from the local backend (docs/LOCAL_DEV.md) |
| `ALLOW_UNSIGNED_CONTENT=true` | Accepts unsigned config and packs (docs/SIGNED_CONTENT.md) |

`DEMO_DATA=true` is not a developer switch: it makes a preview build that
runs on made-up data only, for screenshots, and works in release builds.

`tool/ci/check_release_defines.sh` fails CI if `deploy/app.defines.json` sets
any of the switches above.

## Beta tools: tester builds and store builds

Settings > Beta tools (shake to report a bug, learning stats, report a bug)
follows `Env.betaBuild`:

| Build | Beta tools |
|---|---|
| Debug or profile, no define | On |
| Release with `BETA_BUILD=true` | On |
| Release without `BETA_BUILD` | Off |
| Any build with `STORE_BUILD=true` | Off, whatever `BETA_BUILD` says |

The tester builds (CI's release APK, `android-latest`, TestFlight and the
unsigned IPA) read `deploy/app.defines.json`, which sets `BETA_BUILD` to
`"true"`, so they keep Beta tools exactly as before. CI checks that the file
keeps it.

**A store build must pass `--dart-define=STORE_BUILD=true`.** It can then
use the same defines file as the tester builds. `tool/release/build_store.sh`
does this.

## Obfuscation and Android R8

| Setting | Tester builds today | Store builds (`tool/release/build_store.sh`) |
|---|---|---|
| R8 shrinking and renaming of Java/Kotlin code | On (the Flutter Gradle plugin turns it on for every release build) | On |
| Extra R8 settings (`android/app/proguard-strict.pro`) | Off | On (`pulseStrictR8=true`) |
| Dart `--obfuscate --split-debug-info` | Off | On |

`proguard-strict.pro` removes plugins' verbose, debug and info lines from the
Android log and keeps line numbers in stack traces. It is off unless the
Gradle property `pulseStrictR8` is `true`
(`ORG_GRADLE_PROJECT_pulseStrictR8=true`, `-PpulseStrictR8=true`, or a line in
`~/.gradle/gradle.properties`). It has not been through a release APK build
with all plugins or a run on a device yet, so it stays off by default: build
a release APK with it, install it and log a payment by voice, SMS and mail
before turning it on for a store build.

`--obfuscate` renames Dart classes, so code must never decide anything from
`runtimeType.toString()`. Offline errors are recognised by
`isConnectionProblem` (`lib/core/network/connection_errors.dart`), which
checks types instead.

Keep the symbol files (`build/symbols/...`) and R8's mapping file
(`build/app/outputs/mapping/release/mapping.txt`) with each store build, in
private storage, never as a public download: they turn crash traces back
into readable ones. To read a trace:

```
flutter symbolize -i trace.txt -d build/symbols/android/<build>/app.android-arm64.symbols
```

### Wiring a store workflow later

A store workflow can call `tool/release/build_store.sh android|ios`, then
upload `build/symbols` and the mapping file somewhere private (not
`actions/upload-artifact` on this public repo). Android store builds also
need the Play upload key; the beta key is for friends-and-family builds only.

## Bug report redaction and test data

Bug report logs and notes go through `Redactor` (`lib/bugreport/redactor.dart`):
besides amounts, contacts and digits it removes the values of camelCase and
snake_case fields (`merchantRaw`, `payee_name`), mail and policy fields
(`sender`, `subject`, `from`, `bank`, `policy`, `folio`), references that mix
letters and digits (including a PAN), and shop names written in capitals.

Fixtures under `test/` and `integration_test/` are invented.
`test/design/fixture_privacy_test.dart` fails on a full card number (other
than published test numbers) or the repository owner's full name; set
`PULSE_FIXTURE_PRIVATE_NAMES` (comma-separated) to check more names on a
local run, and never commit that list.
