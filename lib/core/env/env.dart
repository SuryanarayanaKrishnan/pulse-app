import 'package:flutter/foundation.dart' show kReleaseMode, visibleForTesting;

/// Build-time configuration via `--dart-define`.
class Env {
  const Env._();

  /// Single place to rename the product.
  static const appName = 'Pulse';
  static const tagline = 'Your money, in rhythm.';

  /// Backend base URL (no trailing `/v1`). Optional: personal data and
  /// compute live on the phone; the backend only serves shared features
  /// (auth, splits, family, backup, the card catalog and price cache).
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const posthogKey = String.fromEnvironment('POSTHOG_API_KEY');
  static const posthogHost = String.fromEnvironment(
    'POSTHOG_HOST',
    defaultValue: 'https://eu.i.posthog.com',
  );

  /// Logo.dev publishable key (pk_…, safe to ship in the app) for real shop
  /// logos. Empty: the "Shop logos" switch is hidden and every row keeps its
  /// initials mark, so nothing is fetched (docs in lib/core/logos/).
  static const logoDevKey = String.fromEnvironment('LOGO_DEV_KEY');

  /// Base64 Ed25519 public key that verifies `/v1/config`, content packs and
  /// the shared merchant map. Release builds accept downloads signed by this
  /// key only; empty means they run on the bundled copies. Debug builds can
  /// accept unsigned content with `--dart-define=ALLOW_UNSIGNED_CONTENT=true`
  /// (see `SignedContentMode`, docs/SIGNED_CONTENT.md).
  static const configPublicKey = String.fromEnvironment('CONFIG_PUBLIC_KEY');

  /// Dev convenience: skip onboarding, sign-in and connect steps.
  /// `--dart-define=DEV_SKIP_ONBOARDING=true`, debug and profile builds only;
  /// release builds ignore it (see [devOnly]).
  static bool get devSkipOnboarding => devOnly(_devSkipOnboardingDefine);
  static const _devSkipOnboardingDefine = bool.fromEnvironment(
    'DEV_SKIP_ONBOARDING',
  );

  /// Local dev only: fetch a token from the local backend's `POST /v1/dev/token`
  /// (needs ALLOW_DEV_AUTH=true there). Ignored in release builds; see
  /// [devAuthEnabled]. `--dart-define=DEV_AUTH=true`.
  static const devAuth = bool.fromEnvironment('DEV_AUTH');

  /// [devAuth], but never in a release build.
  static bool get devAuthEnabled => devOnly(devAuth) && useApi;

  /// True when this is a release build ([kReleaseMode]), or when a test
  /// pretends to be one through [debugReleaseOverride].
  static bool get isRelease => debugReleaseOverride ?? kReleaseMode;

  /// A developer switch passed with `--dart-define`: honoured in debug and
  /// profile builds, always off in a release build, whatever was passed.
  static bool devOnly(bool define) => define && !isRelease;

  /// Public iCloud share links of the four prebuilt Shortcuts (Shortcuts >
  /// share > Copy iCloud Link). Empty until built: the setup screen then shows
  /// the shortest in-app instruction instead. See docs/SHORTCUT_LINKS.md.
  /// Pass with `--dart-define=SHORTCUT_LINK_WALLET=https://www.icloud.com/shortcuts/...`.
  static const shortcutLinkWallet = String.fromEnvironment(
    'SHORTCUT_LINK_WALLET',
  );
  static const shortcutLinkBankSms = String.fromEnvironment(
    'SHORTCUT_LINK_BANK_SMS',
  );
  static const shortcutLinkCapture = String.fromEnvironment(
    'SHORTCUT_LINK_CAPTURE',
  );
  static const shortcutLinkAskCapture = String.fromEnvironment(
    'SHORTCUT_LINK_ASK_CAPTURE',
  );

  /// URL scheme registered in `ios/Runner/Info.plist` (`pulse://ingest?...`).
  static const urlScheme = 'pulse';

  /// Run on the built-in demo data instead of the on-device ledger
  /// (screenshots, demos): `--dart-define=DEMO_DATA=true`.
  static const demoData = bool.fromEnvironment('DEMO_DATA');

  /// Sample data is for preview/debug builds only. A release build always
  /// runs on the person's own on-device ledger, never on made-up data.
  static bool get sampleAllowed => debugReleaseOverride != null
      ? !debugReleaseOverride!
      : (demoData || !kReleaseMode);

  /// Tests only: pretend to be a release build (true) or not (false) so the
  /// release-only guards can be exercised. Null in production.
  @visibleForTesting
  static bool? debugReleaseOverride;

  /// Beta tools (Settings > Beta tools, shake to report a bug, learning
  /// stats). On in debug and profile builds. In release builds they are on
  /// only with `--dart-define=BETA_BUILD=true`, which the tester builds get
  /// from `deploy/app.defines.json`. A store build passes
  /// `--dart-define=STORE_BUILD=true`, which turns them off whatever else is
  /// set (docs/RELEASE_BUILDS.md).
  static bool get betaBuild => debugBetaOverride ?? resolveBetaBuild();

  static const _betaDefined = bool.hasEnvironment('BETA_BUILD');
  static const _betaDefine = bool.fromEnvironment('BETA_BUILD');
  static const _storeDefine = bool.fromEnvironment('STORE_BUILD');

  /// The rule behind [betaBuild], with each input replaceable for tests.
  @visibleForTesting
  static bool resolveBetaBuild({
    bool? release,
    bool? betaDefined,
    bool? betaDefine,
    bool? storeBuild,
  }) {
    if (storeBuild ?? _storeDefine) return false;
    if (betaDefined ?? _betaDefined) return betaDefine ?? _betaDefine;
    return !(release ?? isRelease);
  }

  /// Tests only: force [betaBuild]. Null in production.
  @visibleForTesting
  static bool? debugBetaOverride;

  /// Optional bug-report endpoint (docs/BUG_REPORTS.md). Empty: reports go
  /// through the system share sheet only. Never put a token here.
  static const bugReportUrl = String.fromEnvironment('BUG_REPORT_URL');

  /// True when a backend is configured (for shared features only).
  static bool get useApi => apiBaseUrl.isNotEmpty;

  static bool get hasSupabase =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
  static bool get hasPosthog => posthogKey.isNotEmpty;
}
