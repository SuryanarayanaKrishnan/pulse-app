# Install Pulse for free (Android and iPhone)

Everything here costs nothing: GitHub Actions free minutes, a free Apple ID, no developer accounts. The backend (when you use one) is Oracle Always Free plus Supabase free; nothing in these builds needs it.

## Android (APK)
Every push and pull request runs `CI` (`.github/workflows/ci.yml`) on Linux: `flutter analyze`, `flutter test` (includes the device-free smoke test in `test/smoke/`) and an APK build.
1. GitHub repo > Actions > **CI** > pick the latest green run > download the **Pulse-android-apk** artifact (zip) and unzip it.
2. Copy `app-release.apk` to the phone (USB, Drive, email to yourself), open it, and allow *Install unknown apps* for the app you opened it from.
3. Open Pulse. SMS and notification capture ask for their permissions in the Connect step.

Signing: CI signs the release APK with a stable **beta key** kept only in repo secrets (`ANDROID_KEYSTORE_B64` / `ANDROID_KEYSTORE_PASSWORD`, see `docs/CD.md`), so every CI build installs over the previous one and data stays. Without those secrets (local builds, fork PRs) `android/app/build.gradle.kts` falls back to the debug key; a debug-signed APK will not install over a beta-signed one (signature conflict — uninstall first, which deletes app data, so use *Backup* first). A real release keystore is only needed for Google Play. The rolling `android-latest` release carries the same APK with a changelog.

Two free iPhone routes. If you can borrow a Mac, use route A (simplest). Otherwise use route B from Windows.

## Route A: with a friend's Mac (no GitHub build needed)
One-time setup on the Mac, about an hour mostly waiting on downloads:
1. Install **Xcode** from the Mac App Store, open it once and accept the licence and extra components.
2. Install Flutter (flutter.dev/install/macos), then run `flutter doctor` and fix what it flags (CocoaPods etc.).
3. Xcode > Settings > Accounts > **+** > sign in with your free Apple ID (a spare one is wise).
4. Clone the repo, run `flutter pub get`, then `open ios/Runner.xcworkspace`. For **both** targets (Runner *and* PulseWidget) > Signing & Capabilities tick *Automatically manage signing* and choose your Apple ID as Team. If you change the bundle identifier, change both together and keep the widget a sub-identifier of the app: app `com.yourname.pulse`, widget `com.yourname.pulse.PulseWidget`. Changing only the app leaves the widget un-signable. Note the widget caveat below: the App Group name is currently fixed in code, so on this route the widget may stay on "Open Pulse" even when the app runs fine.
5. Plug in the iPhone, tap **Trust**. On the iPhone enable Settings > Privacy & Security > **Developer Mode** (appears once Xcode sees the phone), restart.
6. Run `flutter run --release -d <your iPhone> --dart-define-from-file=deploy/app.defines.json` (see `flutter devices`; without the defines file the backend-backed features are off, unlike the CI IPA). Then on the phone: Settings > General > **VPN & Device Management** > trust your Apple ID. iOS 16 or newer is required.

Same free-account limits apply: the app expires after **7 days** (run step 6 again with the phone plugged in to refresh; your data stays) and you can have 3 sideloaded apps. Always use `--release`; debug builds stop working when the cable is unplugged.

## Route B: from Windows (fallback)

No Apple Developer Program ($99/yr) needed. You build an unsigned app on GitHub, then sign it yourself with a free Apple ID using Sideloadly.

## 1. Get the .ipa
GitHub repo > **Releases** > **`ios-latest`** > download **`Pulse-unsigned.ipa`**. Check the release notes first: the `sha:` line is the exact commit inside the IPA — only install it if that is the build you mean to test, because the rolling release is only replaced when a build passes (below). The workflow also runs on a schedule (Mon and Thu 02:00 UTC, only when app code changed) and on `v*` tags. To force a fresh one: Actions > **iOS unsigned IPA (free sideload)** > Run workflow (branch `main`), then download the **Pulse-unsigned-ipa** artifact (kept 14 days) or wait for `ios-latest` to update. Allow well over 15 minutes: every build first runs the full iPhone release-QA journeys (`ios-journeys.yml`) and publishes nothing if any journey fails, so `ios-latest` always stays on the last build that passed. The build itself is `flutter build ios --release --no-codesign` with `deploy/app.defines.json`, ad-hoc signed inside-out (frameworks, widget extension, app) so the App Group entitlement is visible to the re-signing tool, then zipped as `Payload/Runner.app` in `Pulse-unsigned.ipa`.

## 2. One-time Windows setup
1. Install **iTunes** and **iCloud** from apple.com (the direct downloads, not the Microsoft Store versions; Sideloadly needs them for the USB driver).
2. Install **Sideloadly** from sideloadly.io (AltStore also works, but Sideloadly is simpler for one app).
3. Use a free Apple ID (a spare one is wise: you type its password into Sideloadly; turn on two-factor and use the code it asks for).

## 3. Install
1. Plug in the iPhone, tap **Trust this computer**.
2. Open Sideloadly, select your iPhone at the top left, drag in `Pulse-unsigned.ipa`, enter the Apple ID, click **Start** and enter the 2FA code and the Apple ID password when asked. Leave *Advanced options* alone — in particular do not tick any "remove app extensions" option, which deletes the Pulse widget — unless it reports a bundle ID clash; then change the bundle ID to something unique such as `com.yourname.pulse` and use that same ID on every re-sign.
3. On the iPhone: Settings > Privacy & Security > **Developer Mode** > on, then restart. (The switch only appears after the first sideload attempt.)
4. Settings > General > **VPN & Device Management** > tap your Apple ID > **Trust**.
5. Open Pulse.

## Limits of the free route
- The signature **expires every 7 days**. Re-sign on a fixed day, for example every Sunday evening: plug the phone in, open Sideloadly, drag in the same (or a newer) .ipa and click Start with the same Apple ID and bundle ID. Your data stays: re-signing over the installed app does not wipe it. Don't delete the app, and don't change the bundle ID between re-signs (that installs a second, empty copy). After 7 days without re-signing the app will not open until you do. If the app does get deleted, install it again and sign in with the same email: the encrypted cloud backup (on automatically once signed in) is restored by itself, up to the last change. Use the same Apple ID and bundle ID so the phone's Keychain still holds the key; otherwise Pulse asks for the 12 words under Settings > Backup > Show recovery phrase. Sideloadly's *Auto-refresh* (keep it running on the PC, phone on the same Wi-Fi) can do this for you.
- Free Apple IDs can have **3 sideloaded apps** at once and create about 10 new app IDs a week.
- **Friends** can't use your signing. Each friend must sideload the .ipa themselves with their own Apple ID and computer. This is fine for one or two people, poor for a wider beta.
- No push notifications. The Home Screen widget needs an App Group (see below).

## The Home Screen widget on a free Apple ID
The .ipa carries a WidgetKit extension (`PulseWidget.appex`) that shows safe-to-spend today, the next card bill and the best card to use. The app hands it that text through an App Group (`group.com.pulse.pulse`), and the CI build signs both with that entitlement so a re-signing tool can see it.
- **AltStore or SideStore** register an App Group for a free Apple ID and rename it; Pulse reads the new name from `ALTAppGroups` in its Info.plist, so the widget gets its numbers. This is the route most likely to work.
- **Sideloadly**: the app and the widget install, but whether a free Apple ID gets the App Group depends on the Sideloadly version. If the widget only says "Open Pulse to load", the App Group was not granted: use AltStore, or a paid account.
- The widget is a second app ID, so a free Apple ID's limit of about 10 new app IDs a week counts it.
- With a **paid** account (yours or a friend's), add the App Group in the developer portal, or let Xcode do it in route A, and the widget works fully.

To add the widget to the Home Screen: open Pulse once first, then long-press an empty spot > **Edit** > **Add Widget** > search **Pulse** > small (safe-to-spend) or medium (adds next card bill and best-card picks). Lock Screen rectangle and inline sizes are available too. If Pulse is not in the widget list, the IPA predates the widget or its extension was removed during signing.

Known gap on the Xcode route (route A): both Swift sides look for `ALTAppGroups` first and otherwise fall back to the fixed `group.com.pulse.pulse`. Xcode does not inject `ALTAppGroups`, so if automatic signing registers a different App Group under your team (or cannot register `group.com.pulse.pulse` because another team owns it), the app and widget will not share a container and the widget stays on "Open Pulse". Reading the granted group from the provisioning profile would fix this; until then AltStore/SideStore is the route most likely to show widget numbers on a free Apple ID.

To add the widget target again after changing the Xcode project by hand, run `ruby tool/add_ios_widget.rb` (needs `gem install xcodeproj`); it does nothing when the widget is already there.

## When to pay
TestFlight ($99/yr) removes the 7-day expiry and lets friends install from a link. See `docs/TESTFLIGHT.md` and the TestFlight workflow, which stays ready for later.

## AltStore instead of Sideloadly
Install AltServer on Windows, install AltStore on the phone, then in AltStore > My Apps > **+** choose the .ipa. AltServer refreshes it in the background while the PC is on and on the same Wi-Fi.

## Free-minutes budget
This repo is public, so standard GitHub-hosted runner minutes are free and the table below is about runner time and turnaround, not a bill. (If the repo ever goes private, GitHub Free gives 2,000 Actions minutes a month, Linux counts 1x and macOS 10x, and the iOS schedule's guard of 8 scheduled runs a month is what keeps it inside that.) Approximate costs with the caches in place:

| Workflow | Runner | Runs when | Cost per run | Per month |
|---|---|---|---|---|
| `CI` (analyze + test, APK) | ubuntu | every push to main and PR | about 12-15 min | 30 runs is about 450 min |
| `Android emulator smoke` | ubuntu | manual only | about 20 min | use sparingly |
| `iOS unsigned IPA` | macos | schedule Mon/Thu, manual, or tag `v*`; release-QA journeys run first | QA (up to ~95 min) + build | schedule guard: at most 8 scheduled runs a month |
| `TestFlight` | macos | skipped until `IOS_BUNDLE_ID` is set | 0 until set up | n/a |

Keep turnaround sane: rebuild the iPhone IPA only when you need a new version (a re-sign every 7 days reuses the **same** .ipa; it does not need a new build), and remember a manual iOS build also runs the full release-QA journeys first. Old runs in a superseded PR are cancelled automatically.

## Native code compile check
The Kotlin capture code (SMS receiver, notification listener) compiles in every `CI` APK build. The Swift App Intent inbox (`ios/Runner/ShortcutCapture.swift`) compiles in the iOS build. If either breaks, the build log shows the compiler error; paste it back to fix.

## Smoke tests
- `test/smoke/app_smoke_test.dart` (runs in `flutter test`, no device): boots the real app on an in-memory database and walks first run, tour, start fresh, add cards, a simulated tap with the right/wrong-card note, Home, Settings > Privacy, Review, Budget and Wealth. Any framework exception fails it.
- `Android emulator smoke` workflow (manual): installs the debug APK on an API 30 emulator, launches it, and uploads `logcat.txt`, `launch.png` and `summary.txt` as the **emulator-smoke** artifact. It fails if logcat shows a crash or the process is gone.
