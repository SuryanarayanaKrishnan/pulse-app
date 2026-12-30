import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:workmanager/workmanager.dart';

import '../capture/kv_store.dart';
import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/sms_parser.dart' show defaultParserRegistry;
import '../core/env/env.dart';
import '../core/learning/global_merchant_map_loader.dart';
import '../core/learning/learning_controller.dart';
import '../core/learning/merchant_memory.dart';
import '../core/packs/content_packs.dart';
import '../core/packs/parser_rules.dart';
import '../core/privacy/secure_session_storage.dart';
import '../core/privacy/secure_storage.dart';
import '../core/remote_config/remote_config.dart';
import 'gmail_fill_providers.dart';
import 'local/database.dart' show PulseDatabase;
import 'local/open.dart';
import 'mail_trigger.dart';
import 'providers.dart';

/// The OS task that reads connected mailboxes while Pulse is closed (#428).
/// Its id is also listed in iOS's `BGTaskSchedulerPermittedIdentifiers`
/// and registered in `AppDelegate.swift`.
const mailRefreshTaskId = 'pulse.mail.refresh';

/// One check asked for by a mail alert while Pulse is not on screen (#755;
/// `MailAlerts.kt`).
const mailCheckTaskId = 'pulse.mail.check';

/// How often the OS is asked to run it. Each run is the same quick check as
/// an app open (one small call when nothing is new, #753; the full read
/// keeps its own pace, [gmailRefillEvery]), so a missed run costs nothing:
/// the next one or the next app open catches up.
const mailRefreshEvery = Duration(minutes: 30);

/// '1' while at least one mailbox is connected: the background run checks
/// it before opening anything, and the schedule is only touched when it
/// changes.
const mailBackgroundKey = 'mail.background';

/// The minutes the OS schedule was last set to, so an update that changes
/// [mailRefreshEvery] reaches phones that already had a schedule.
const mailScheduleKey = 'mail.background.minutes';

bool get mailBackgroundSupported =>
    !kIsWeb && !Env.demoData && (Platform.isAndroid || Platform.isIOS);

/// Registers or cancels the periodic task with the OS.
abstract class MailRefreshScheduler {
  Future<void> schedule();
  Future<void> cancel();
}

/// Android: WorkManager, only with a network and a battery that is not low.
/// iOS: a BGAppRefresh task; iOS decides when (and whether) it runs, so
/// reading on app open stays the dependable path there.
class WorkmanagerMailScheduler implements MailRefreshScheduler {
  const WorkmanagerMailScheduler();

  @override
  Future<void> schedule() => Workmanager().registerPeriodicTask(
    mailRefreshTaskId,
    mailRefreshTaskId,
    frequency: mailRefreshEvery,
    initialDelay: mailRefreshEvery,
    constraints: Constraints(
      networkType: NetworkType.connected,
      requiresBatteryNotLow: true,
    ),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
  );

  @override
  Future<void> cancel() => Workmanager().cancelByUniqueName(mailRefreshTaskId);
}

/// Keeps the background read in step with the connected mailboxes: on when
/// at least one is connected, off when none is. Called on every fill; the
/// OS is only asked when that changes. Never throws.
Future<void> syncMailBackground(
  KvStore kv, {
  required bool connected,
  MailRefreshScheduler? scheduler,
  bool? supported,
  MailTriggerPlatform? trigger,
}) async {
  // Whether a mail alert should start a check at all; the phone keeps it.
  // Not waited for: reading mail never depends on it.
  unawaited((trigger ?? const MailTriggerPlatform()).setConnected(connected));
  try {
    final was = await kv.read(mailBackgroundKey) == '1';
    final every = '${mailRefreshEvery.inMinutes}';
    if (was == connected &&
        (!connected || await kv.read(mailScheduleKey) == every)) {
      return;
    }
    if (supported ?? mailBackgroundSupported) {
      final s = scheduler ?? const WorkmanagerMailScheduler();
      connected ? await s.schedule() : await s.cancel();
    }
    // Written after the OS took it, so a failed attempt is tried again.
    await kv.write(mailBackgroundKey, connected ? '1' : '0');
    if (connected) await kv.write(mailScheduleKey, every);
  } on Object catch (e) {
    debugPrint('Background mail read not scheduled: $e');
  }
}

/// One unattended mail read, in the OS's background isolate (the app may
/// not be running). Returns false only when a retry makes sense.
///
/// [check] says what woke it. [overrides] is for the emulator test, which
/// has no real mailbox.
Future<bool> runBackgroundMailRefresh({
  MailCheck check = MailCheck.background,
  List<Override> Function(PulseDatabase db)? overrides,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final kv = SharedPrefsKvStore();
  // Cheap exit before opening anything: is a mailbox even connected?
  if (await kv.read(mailBackgroundKey) != '1') return true;
  if (Env.hasSupabase) {
    try {
      // Same Keychain/Keystore session the app saved.
      await startSupabase(
        url: Env.supabaseUrl,
        publishableKey: Env.supabaseAnonKey,
      );
    } on SecureStorageReadError catch (e) {
      // Not readable right now: nothing was deleted; let the OS retry later.
      debugPrint('Sign-in session not readable yet: ${e.cause.runtimeType}');
      return false;
    } catch (_) {
      // Already initialised in a warm isolate.
    }
  }
  // Bank-email wordings from the downloaded pack, as at app start.
  try {
    final packs = ContentPackService(
      kv: SharedPrefsKvStore(),
      config: RemoteConfigService(
        kv: SharedPrefsKvStore(),
        publicKeyB64: Env.configPublicKey,
      ),
    );
    await packs.load(const ['parser_rules']);
    applyParserRules(defaultParserRegistry, packs.pack('parser_rules'));
  } on Object {
    // The bundled wordings still read the common alerts.
  }
  final learningKv = SharedPrefsKvStore();
  final map = await GlobalMerchantMapLoader(kv: learningKv).load();
  final memory = MerchantMemory(learningKv);
  await memory.load();
  final db = await openEncryptedDatabase(background: false);
  try {
    return await refreshMailIn([
      databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
      globalMerchantMapProvider.overrideWithValue(map),
      merchantMemoryProvider.overrideWithValue(memory),
      ...?overrides?.call(db),
    ], check: check);
  } finally {
    await db.close();
  }
}

/// The read itself, on the same code as an app open: every connected
/// mailbox that is due, then the receipts from the same mailboxes.
/// Separate from the OS plumbing so tests can run it.
Future<bool> refreshMailIn(
  List<Override> overrides, {
  MailCheck check = MailCheck.background,
}) async {
  final c = ProviderContainer(overrides: overrides);
  try {
    await c.read(gmailFillProvider.notifier).check(check, headless: true);
    return true;
  } on Object catch (e) {
    debugPrint('Background mail read failed: $e');
    return false;
  } finally {
    c.dispose();
  }
}

/// The fill's hook (one line in [GmailFillController.start]): after the
/// connected mailboxes are listed, the background read follows them.
Future<void> mailBackgroundFollows(Ref ref, List<Object> mailboxes) =>
    syncMailBackground(
      ref.read(kvStoreProvider),
      connected: mailboxes.isNotEmpty,
    );
