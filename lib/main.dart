import 'core/demo/demo_gate.dart';
import 'data/demo_seed.dart';
import 'core/learning/contribution_transport.dart';
import 'core/learning/http_learning.dart';
import 'core/learning/global_merchant_map_loader.dart';
import 'core/learning/learning_controller.dart';
import 'core/learning/merchant_memory.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'app.dart';
import 'core/theme/font_licences.dart';
import 'core/logos/merchant_logos.dart';
import 'bugreport/bug_log.dart';
import 'capture/inbox_files.dart';
import 'capture/kv_store.dart';
import 'core/analytics/analytics.dart';
import 'core/analytics/gated_analytics.dart';
import 'core/analytics/privacy_controller.dart';
import 'core/env/env.dart';
import 'core/log/release_logging.dart';
import 'core/network/api_client.dart';
import 'core/engine/sms_parser.dart' show defaultParserRegistry;
import 'core/packs/content_packs.dart';
import 'core/packs/parser_rules.dart';
import 'core/remote_config/remote_config.dart';
import 'core/privacy/app_lock.dart';
import 'core/privacy/protected_kv_store.dart';
import 'core/privacy/reset_everything.dart';
import 'core/privacy/secure_session_storage.dart';
import 'core/privacy/secure_storage.dart';
import 'core/privacy/screen_privacy.dart';
import 'data/local/catalog_service.dart';
import 'backup/background.dart';
import 'backup/kv_mirror.dart';
import 'data/local/database.dart';
import 'data/local/open.dart';
import 'data/local/db_key.dart';
import 'data/local/encrypted_attachments.dart';
import 'data/local/protected_files.dart';
import 'data/local/protected_files_migration.dart';
import 'data/mail_trigger.dart';
import 'data/providers.dart';
import 'features/auth/session.dart';
import 'features/discover/feature_news.dart' show stampFeatureRelease;
import 'features/onboarding/start_choice.dart';
import 'features/voice/voice_launch.dart';

var _started = false;

/// Extra provider overrides for the on-simulator release QA suite
/// (integration_test/journeys_test.dart): it feeds recorded speech in place
/// of the microphone and a known file in place of the file picker. Always
/// empty in the app.
@visibleForTesting
List<Override> qaOverrides = const [];

Future<void> main() async {
  // Release builds print nothing to the device log.
  quietConsoleInRelease();
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicences();
  // "Erase everything" runs main again to rebuild everything: set these up only once.
  if (!_started) {
    _started = true;
    BugLog.instance.installErrorHooks();
    // The app icon's "Log by voice" and the iPhone action: registered before
    // anything slow, so they work even while the rest is still starting.
    unawaited(VoiceLaunch.start());
    // Answers "an email just arrived" from the first moment, too.
    const MailTriggerPlatform().start();
  }
  appRestartHook = main;
  appQuiesceHook = () async {
    runApp(const _Erasing());
    // In the background no frame comes; erasing must not wait for one.
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 1),
      onTimeout: () {},
    );
  };
  if (Env.hasSupabase) {
    // The sign-in session lives in the Keychain/Keystore. Started outside the
    // once-only block so "Try again" can retry a read that failed.
    try {
      await startSupabase(
        url: Env.supabaseUrl,
        publishableKey: Env.supabaseAnonKey,
      );
    } on SecureStorageReadError catch (e) {
      debugPrint('Sign-in session not readable yet: ${e.cause.runtimeType}');
      runApp(_StartupError(message: '$e', onRetry: main));
      return;
    }
  }

  // The app lock is off until chosen; its choice lives on this phone only.
  final appLock = AppLockController(
    SharedPrefsKvStore(),
    LocalAuthAuthenticator(),
  );
  await appLock.load();

  // The app switcher cover and what a locked phone may show; on this phone
  // only, handed to the native side on every start.
  final privacyPlatform = MethodChannelPrivacyPlatform();
  final screenPrivacy = ScreenPrivacyController(
    SharedPrefsKvStore(),
    appLock,
    privacyPlatform,
  );
  await screenPrivacy.load();

  // Sharing is off until the person says yes; everything goes through the gate.
  final privacy = PrivacyController(SharedPrefsKvStore());
  await privacy.load();
  // "Help improve categories": off until chosen; no upload endpoint is
  // configured without a backend, so nothing is sent (docs/LEARNING.md).
  final learningKv = SharedPrefsKvStore();
  final merchantMap = await GlobalMerchantMapLoader(kv: learningKv).load();
  final learningDio = Env.useApi ? anonymousClient(Env.apiBaseUrl) : null;
  final learning = LearningController(
    learningKv,
    map: merchantMap,
    transport: learningDio == null
        ? const DisabledContributionTransport()
        : HttpContributionTransport(learningDio),
  );
  await learning.load();
  // What this person confirmed before; stays on this phone.
  final merchantMemory = MerchantMemory(learningKv);
  await merchantMemory.load();
  // The shared map improves with everyone's confirmations; a newer one applies next launch.
  if (learningDio != null) {
    unawaited(
      refreshMerchantMap(learningDio, kv: learningKv, current: merchantMap),
    );
  }
  final analytics = GatedAnalytics(buildAnalytics(), privacy);
  try {
    await analytics.init();
  } catch (e) {
    debugPrint('Analytics init failed: $e');
  }

  // Shop logos stay off unless the person turned them on (Settings).
  unawaited(MerchantLogos.instance.load());

  // Feature flags: bundled/cached first, a signed refresh in the background.
  final remoteConfig = RemoteConfigService(
    kv: SharedPrefsKvStore(),
    dio: Env.useApi ? buildApiClient() : null,
    publicKeyB64: Env.configPublicKey,
  );
  await remoteConfig.load();
  final packs = ContentPackService(
    kv: SharedPrefsKvStore(),
    config: remoteConfig,
    dio: Env.useApi ? buildApiClient() : null,
  );
  await packs.load(const [
    'tips',
    'walkthrough',
    'parser_rules',
    'source_status',
    'capture_setup',
    'card_combos',
    'card_news',
  ]);
  // Bank-text wordings from the pack (bundled or last verified download).
  applyParserRules(defaultParserRegistry, packs.pack('parser_rules'));
  unawaited(
    remoteConfig.refresh().then((_) => packs.refresh()).then((changed) {
      if (changed.contains('parser_rules')) {
        applyParserRules(defaultParserRegistry, packs.pack('parser_rules'));
      }
    }),
  );

  // The ledger lives in an encrypted database on this phone. Without it the
  // app must not pretend to work, so a failure stops here.
  PulseDatabase? db;
  final kv0 = SharedPrefsKvStore();
  if (!Env.demoData) {
    try {
      db = await openEncryptedDatabase();
      final catalog = CatalogService(
        db: db,
        dio: Env.useApi ? buildApiClient() : null,
      );
      await catalog.loadBundled();
      // A restored database brings back the preferences that were mirrored
      // into it (bank senders added, what the AI learned...).
      try {
        await restoreKvFromDb(kv0, db);
      } on Object catch (e) {
        debugPrint('Preference restore skipped: $e');
      }
      // Queued bank texts, Ask Pulse chats and memory, and household invites
      // that earlier versions kept in preferences move into the database
      // before anything reads them. A failed move keeps the old copy.
      try {
        await migrateProtectedKv(plain: kv0, db: db);
      } on Object catch (e) {
        debugPrint('Moving personal values into the database skipped: $e');
      }
      unawaited(keepAppleInboxOutOfDeviceBackup());
      // A newer catalog is a bonus; never block start-up on the network.
      unawaited(catalog.checkForUpdate());
      // Registers the daily backup task with the OS (no-op where unsupported).
      await initBackgroundBackup();
      // Files saved by earlier versions move into encrypted storage, once,
      // in the background; until then they open from where they are.
      unawaited(
        ProtectedFilesMigration(
          db: db,
          storage: EncryptedAttachmentStorage(keys: SecureStorageKeyStore()),
          legacyDir: legacyAttachmentsDir,
        ).run().then<void>(
          (_) {},
          onError: (Object e) {
            debugPrint('Moving files into private storage stopped: $e');
          },
        ),
      );
    } catch (e, s) {
      debugPrint('Local database failed to open: $e\n$s');
      runApp(_StartupError(message: '$e', onRetry: main));
      return;
    }
  }

  // Remembered first-launch steps and the sample/fresh choice: a returning
  // person goes straight in.
  final kv = SharedPrefsKvStore();
  // Before the session writes its first-run flags: tells a new install
  // (nothing is "New" in Search) from an update (what it brought is).
  await stampFeatureRelease(kv);
  final session = await SessionController.load(kv);
  String? choice;
  try {
    choice = await kv.read(startChoiceKey);
  } catch (_) {}
  // A new install opens on the demo household: the real app over an
  // in-memory ledger, labelled as made up. A failure only skips the demo.
  PulseDatabase? demoDb;
  if (session.demo && db != null) {
    try {
      demoDb = await openDemoHousehold();
      DemoGate.db = demoDb;
    } catch (e, s) {
      debugPrint('Demo household failed to open: $e\n$s');
      session.leaveDemo();
    }
  }
  var sample = StartChoice.parse(choice) == StartChoice.sample;
  if (sample && !Env.sampleAllowed) {
    // Release builds never run on sample data: move earlier testers who
    // picked it onto their own ledger.
    sample = false;
    try {
      await kv.write(startChoiceKey, StartChoice.fresh.name);
    } catch (_) {}
  }

  runApp(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith((ref) {
          ref.onDispose(session.dispose);
          return session;
        }),
        remoteConfigProvider.overrideWithValue(remoteConfig),
        contentPacksProvider.overrideWithValue(packs),
        privacyControllerProvider.overrideWithValue(privacy),
        appLockProvider.overrideWithValue(appLock),
        screenPrivacyProvider.overrideWithValue(screenPrivacy),
        privacyPlatformProvider.overrideWithValue(privacyPlatform),
        learningControllerProvider.overrideWithValue(learning),
        globalMerchantMapProvider.overrideWithValue(merchantMap),
        merchantMemoryProvider.overrideWithValue(merchantMemory),
        analyticsProvider.overrideWithValue(
          LoggingAnalytics(analytics, BugLog.instance),
        ),
        if (db != null)
          databaseHolderProvider.overrideWith(
            () => DatabaseHolder(demoDb ?? (sample ? null : db), db),
          ),
        ...qaOverrides,
      ],
      child: const PulseApp(),
    ),
  );
}

/// Shown for the moment the app's storage is being erased.
class _Erasing extends StatelessWidget {
  const _Erasing();

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    darkTheme: ThemeData(brightness: Brightness.dark),
    home: Scaffold(
      body: Center(
        child: Semantics(
          liveRegion: true,
          child: const Text('Erasing this phone…'),
        ),
      ),
    ),
  );
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your data could not be opened',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              const Text(
                'Pulse keeps your money data in an encrypted database on this '
                'phone and will not start without it, so nothing is lost or '
                'shown in plain text. Restart the app and try again.',
              ),
              const SizedBox(height: 16),
              Text(message, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 24),
              FilledButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
        ),
      ),
    ),
  );
}
