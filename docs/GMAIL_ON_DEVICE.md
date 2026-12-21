# Gmail read on the phone (#492)

Gmail can be connected and read entirely on the phone. Google's sign-in runs on the device and the read-only Gmail
grant stays there. Pulse's server never holds a Gmail token, an email or a statement.

## Why

`gmail.readonly` is a restricted scope. Google requires a paid yearly security assessment (CASA) when an app's
server can reach restricted-scope data. With the grant only on the phone, the server is out of that. Google's
verification of the app (privacy policy, demo video, scope reason) is still needed before more than 100 people
can connect, and an unverified app's grant ends after 7 days.

## How it switches on

The mode is on when the build has a Google client id for the platform. With no id the app keeps the server route
(`/v1/email-connections/...`) exactly as before.

| Platform | Build value (`--dart-define` or `deploy/app.defines.json`) | Also needed |
|---|---|---|
| iOS | `GOOGLE_IOS_CLIENT_ID` (the iOS OAuth client) | Its reversed id as a URL scheme in `ios/Runner/Info.plist` (`CFBundleURLTypes`). Without it Google's sign-in cannot return to the app. |
| Android | `GOOGLE_WEB_CLIENT_ID` (a Web OAuth client, used as `serverClientId`) | An Android OAuth client in the same Google Cloud project for package `com.pulse.pulse` and the signing key's SHA-1. |

All of these are free. Client ids are public, not secrets.

## Owner setup (Google Cloud console)

| Step | Where |
|---|---|
| 1. Use the same project as the current Gmail sign-in, so the consent screen and its verification carry over | APIs & Services |
| 2. Create an iOS client with bundle id `com.pulse.pulse` | Credentials > Create OAuth client > iOS |
| 3. Create an Android client with the package name and release SHA-1 (and the debug SHA-1 for test builds) | Credentials > Create OAuth client > Android |
| 4. Create (or reuse) a Web client for Android's `serverClientId` | Credentials > Create OAuth client > Web |
| 5. Send the iOS client id and the Web client id; they go in `deploy/app.defines.json`, and the reversed iOS id in `Info.plist` | |

## What runs where

| Piece | Code |
|---|---|
| Sign-in, silent tokens, revoke | `lib/data/local/device_gmail.dart` (`PluginGoogleAuth`, `DeviceGmail`) |
| Connected addresses | Ledger setting `gmail.device.mailboxes` (email, Google user id, status). No tokens. |
| Bank alert emails | Unchanged `GmailFillService`, token from the phone |
| Statement PDFs | `lib/data/local/gmail_statements.dart`, after each mailbox's alert read |
| Receipts | Unchanged `GmailBackedReceiptSource`, token from the phone |

## Known limits

* iOS restores only the last signed-in Google account after a restart. A second mailbox may ask to sign in again
  after the app is closed. Android keeps each account.
* Disconnecting offline removes the mailbox from Pulse but cannot reach Google; the message then asks the person to
  remove Pulse from their Google account's third-party connections.
* Moving to a new phone: the addresses come back with the backup and show "Sign in again"; the grant does not move.
* Server cleanup (stop storing refresh tokens, retire the Gmail routes) is a follow-up in the backend repo once
  every build uses this mode.
