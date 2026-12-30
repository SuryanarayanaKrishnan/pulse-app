import 'share/split_share_providers.dart';
import 'core/ai/ai_review_providers.dart';
import 'core/router/modal_tracker.dart';
import 'features/assistant/assistant_sheet.dart';
import 'features/coach/coach.dart' show coachOpen;
import 'data/welcome_offers_providers.dart';
import 'data/recurring_providers.dart'
    show rescheduleSubscriptionRemindersProvider;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show GestureBinding;

import 'bugreport/shake_host.dart';
import 'features/privacy/lock_gate.dart';
import 'core/learning/learning_controller.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'backup/auto_backup.dart';
import 'backup/backup_providers.dart';
import 'household/household_providers.dart';
import 'sync/sync_providers.dart';
import 'capture/capture_verdict_host.dart';
import 'capture/capture_confirmation.dart';
import 'capture/providers.dart';
import 'core/analytics/analytics.dart';
import 'core/analytics/privacy_controller.dart';
import 'core/env/env.dart';
import 'core/router/router.dart';
import 'core/theme/mood.dart';
import 'core/theme/theme.dart';
import 'core/theme/theme_mode.dart';
import 'data/gmail_fill_providers.dart';
import 'data/mail_trigger.dart';
import 'data/home_widget_sync.dart';
import 'data/providers.dart';
import 'features/splits/auto_settle.dart';
import 'features/auth/session.dart';
import 'features/voice/voice_launch.dart';
import 'core/session/visit_log.dart';
import 'core/widgets/phone_width.dart';
import 'features/demo/demo_bar.dart';
import 'features/privacy/consent_prompt.dart';
import 'features/tour/nudges.dart' show nudgeProvider;
import 'features/discover/feature_news.dart' show featureNewsProvider;
import 'data/local/ingest_pipeline.dart' show IngestPipeline;
import 'features/wealth/holding_reminders.dart';

class PulseApp extends ConsumerStatefulWidget {
  const PulseApp({super.key, this.initialLocation});
  final String? initialLocation;
  @override
  ConsumerState<PulseApp> createState() => _PulseAppState();
}

class _PulseAppState extends ConsumerState<PulseApp>
    with WidgetsBindingObserver {
  late final GoRouter _router;
  final _modals = ModalTracker();

  /// True while the page scrolls: the "+" slides away so it never covers
  /// what is being read, and comes back once scrolling stops.
  final _fabHidden = ValueNotifier<bool>(false);
  Timer? _fabBack;

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    // A sheet's own list (Ask Pulse's chat) is not the page.
    if (_modals.open.value > 0) return false;
    if (n is ScrollUpdateNotification) {
      final d = n.scrollDelta ?? 0;
      if (d.abs() > 3) {
        _fabBack?.cancel();
        if (!_fabHidden.value) _fabHidden.value = true;
      }
    }
    if (n is ScrollEndNotification && _fabHidden.value) {
      _fabBack?.cancel();
      _fabBack = Timer(_fabReturnDelay, () {
        if (mounted) _fabHidden.value = false;
      });
    }
    return false;
  }

  StreamSubscription<CaptureReply>? _confirmSub;
  StreamSubscription<Object?>? _dueSub, _dueNoticeSub;

  Future<void> _onCaptureReply(CaptureReply r) async {
    final db = ref.read(localDatabaseProvider);
    if (r.action == CaptureAction.undo && db != null) {
      await undoCapturedTransaction(db, r.txId);
    }
    _router.go(Routes.activity);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // No-op off Android. Drains buffered SMS/notifications into the offline
    // queue and uploads them.
    ref.read(captureServiceProvider).start();
    _confirmSub = ref
        .read(captureConfirmerProvider)
        .replies
        .listen(_onCaptureReply);
    _refreshWealth();
    _aiReview();
    _wirePipeline(ref.read(ingestPipelineProvider));
    _noteOpen();
    _vaultCheckIn();
    unawaited(_gmailFill());
    // An email just arrived (a mail app's alert, or the iPhone automation).
    const MailTriggerPlatform().listen(_mailArrived);
    _ensureBackupOn();
    _router = buildRouter(
      session: ref.read(sessionProvider),
      analytics: ref.read(analyticsProvider),
      initialLocation: widget.initialLocation,
      modalObserver: _modals,
    );
    _router.routeInformationProvider.addListener(_onRoute);
    _router.routerDelegate.addListener(_onDelegate);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_trackFinger);
    coachOpen.addListener(_onCoach);
    _modals.open.addListener(_onModals);
    final session = ref.read(sessionProvider);
    if (session.demo) {
      ref.read(analyticsProvider).track(AnalyticsEvent.demoStarted);
    }
    _session = session..addListener(_onSession);
    unawaited(
      _visits.start(setUp: session.connected && !session.demo).then((_) {
        if (mounted) _onSession();
      }),
    );
  }

  /// A captured card payment may clear a bill; a Tabby due email may set one.
  /// Runs again when the ledger changes under the app (leaving the demo, a
  /// restore), so the new pipeline is listened to as well.
  void _wirePipeline(IngestPipeline? pipeline) {
    _dueSub?.cancel();
    _dueNoticeSub?.cancel();
    // Messages an older build parked out of sight (a payment that named no
    // card) are placed now, so they show without the person doing anything.
    pipeline?.reprocessPending().catchError((Object e) {
      debugPrint('Reprocess on start failed: $e');
      return 0;
    });
    _dueSub = pipeline?.results.listen((_) => _refreshCardDues());
    _dueNoticeSub = pipeline?.cardDueChanges.listen((_) => _refreshCardDues());
  }

  /// Whether this is still the session in which Pulse was set up.
  late final VisitLog _visits = ref.read(visitLogProvider);

  /// Once the person is set up: ask the one usage question (it is asked
  /// once, ever), on a later visit and never in the first session (#731).
  void _onSession() {
    final s = ref.read(sessionProvider);
    if (s.demo || !s.connected) return;
    unawaited(_visits.noteSetUp());
    if (_usageAsked || s.mustSignIn || !_visits.laterVisit) return;
    if (ref.read(privacyControllerProvider).asked) return;
    _usageAsked = true;
    _askUsageWhenCalm();
  }

  /// The usage question waits for a quiet moment on Home: not over another
  /// tab, a sheet or a walkthrough, and not while a finger is on the screen.
  /// It used to open on a timer over whatever was in front; opening a sheet
  /// cancels the finger's scroll and covers the page, so Cards stopped dead
  /// right after setup under a pop-up nobody asked for (#215).
  void _askUsageWhenCalm() {
    _usageTimer?.cancel();
    _usageTimer = Timer(usageAskDelay, () {
      if (!mounted) return;
      final s = ref.read(sessionProvider);
      if (s.demo || !s.connected || s.mustSignIn) return;
      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      final calm =
          _shownPath == Routes.home &&
          _modals.open.value == 0 &&
          coachOpen.value == 0 &&
          _fingers.isEmpty;
      if (!calm) return _askUsageWhenCalm();
      askForUsageSharingOnce(ctx, ref);
    });
  }

  bool _usageAsked = false;
  Timer? _usageTimer;

  /// Fingers on the screen right now, from every pointer event the app gets.
  final _fingers = <int>{};

  void _trackFinger(PointerEvent e) {
    if (e is PointerDownEvent) _fingers.add(e.pointer);
    if (e is PointerUpEvent || e is PointerCancelEvent) {
      _fingers.remove(e.pointer);
    }
  }

  SessionController? _session;

  /// The address on screen. Read from the delegate: after a redirect the
  /// information provider still holds the old address until the next frame.
  /// A screen pushed on top of a tab (Budget > Import my sheet) keeps the
  /// tab's address in the URL, so this reads the top screen's own location:
  /// otherwise the "+" sat over the pushed screen.
  String get _shownPath {
    final config = _router.routerDelegate.currentConfiguration;
    if (config.isEmpty) return _router.routeInformationProvider.value.uri.path;
    final top = config.last.matchedLocation;
    return top.isEmpty ? config.uri.path : Uri.parse(top).path;
  }

  String? _fabPath;

  /// Changes whenever the address on screen does, including a redirect
  /// (setup finished: /connect becomes /home). The information provider is
  /// not told about a redirect, so Add, Ask and the mic stayed hidden on the
  /// first Home after setup (QA run 1, 2026-12-09). The delegate is, but it
  /// can tell us mid-build, so the change is passed on after the frame.
  final _shown = ValueNotifier<String>('');

  void _onDelegate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final path = _shownPath;
      if (path == _shown.value) return;
      _shown.value = path;
      // A redirect is a new screen too: setup's own scrolling must not leave
      // the buttons slid away on the Home it ends at.
      if (_fabHidden.value) _fabHidden.value = false;
    });
  }

  /// A closed sheet hands the screen back with Add and Ask showing: a chat or
  /// list scrolling inside the sheet must not leave them slid away (Ask
  /// Pulse, release QA run 7, 2026-12-09).
  void _onModals() {
    if (_modals.open.value == 0 && _fabHidden.value) _fabHidden.value = false;
  }

  /// A new screen starts with Add and Ask showing. "Slid away while scrolling
  /// down" belongs to the page that was scrolled: carried over to a tab too
  /// short to scroll, the buttons never came back.
  void _onRoute() {
    final uri = _router.routeInformationProvider.value.uri;
    // Path and query: a view inside a screen (`/activity?view=calendar`,
    // `/cards?pane=combos`) is a feature of its own (#662).
    final location = uri.toString();
    if (location != _openedAt) {
      _openedAt = location;
      // A feature found by hand is not introduced again by a nudge.
      unawaited(ref.read(nudgeProvider.notifier).noteOpened(location));
      // Nor is it marked New in Search any more.
      unawaited(ref.read(featureNewsProvider.notifier).noteOpened(location));
    }
    final path = uri.path;
    if (path == _fabPath) return;
    _fabPath = path;
    if (_fabHidden.value) _fabHidden.value = false;
  }

  /// The last location [_onRoute] passed on as opened.
  String? _openedAt;

  /// A walkthrough scrolls the page to show each part, which reads as
  /// "scrolled down" and slid Add, Ask and the mic away. When it ends they
  /// come back: the first Home after setup showed none (setup video,
  /// 2026-12-09).
  void _onCoach() {
    if (coachOpen.value == 0 && _fabHidden.value) _fabHidden.value = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Nothing can run when the app is deleted: send waiting changes now.
      unawaited(ref.read(backupSchedulerProvider)?.onPaused());
      _visits.paused();
    }
    if (state == AppLifecycleState.resumed) {
      if (_visits.resumed()) _onSession();
      ref.read(captureServiceProvider).onResumed();
      unawaited(VoiceLaunch.checkPending());
      // A new day (or payday) since the app was last in front: move "this
      // month" and everything counted from it on.
      ref.read(todayProvider.notifier).sync();
      _refreshWealth();
      _aiReview();
      _noteOpen();
      _vaultCheckIn();
      unawaited(_gmailFill());
      ref.read(backupSchedulerProvider)?.onResumed();
      _ensureBackupOn();
      ref.read(syncServiceProvider)?.onResumed();
      ref.read(householdSchedulerProvider)?.onResume();
      ref.read(splitShareSchedulerProvider)?.onResume();
      unawaited(ref.read(learningControllerProvider).flushIfDue());
    }
  }

  Future<void> _mailArrived() => _gmailFill(alert: true);

  /// New bank emails since the last read, and the first fill right after
  /// Gmail was connected in the browser. Never throws.
  Future<void> _gmailFill({bool alert = false}) async {
    try {
      final fill = ref.read(gmailFillProvider.notifier);
      await (alert ? fill.check(MailCheck.alert) : fill.start());
    } on Object catch (e) {
      debugPrint('Gmail fill skipped: $e');
    }
  }

  /// A signed-in person always has an encrypted cloud backup, without ever
  /// setting one up (unless they turned it off). Never restores here and
  /// never throws.
  void _ensureBackupOn() {
    try {
      if (!ref.read(sessionProvider).signedIn) return;
      final make = ref.read(autoBackupProvider);
      if (make == null) return;
      unawaited(
        make().ensureOn().catchError(
          (Object e) => AutoBackupOutcome(AutoBackupResult.failed, error: e),
        ),
      );
    } on Object catch (e) {
      debugPrint('Automatic backup check skipped: $e');
    }
  }

  /// The on-device AI's twice-a-day look at payments waiting for a tap. Does
  /// nothing unless the AI is on and a slot has passed. Never throws.
  void _aiReview() {
    try {
      unawaited(ref.read(aiReviewRunnerProvider).runIfDue());
    } on Object catch (e) {
      debugPrint('AI review skipped: $e');
    }
  }

  /// Opening the app is the family vault's check-in (the inactivity timer
  /// restarts). Never blocks and never throws.
  void _vaultCheckIn() {
    try {
      unawaited(
        ref
            .read(vaultServiceProvider)
            .checkIn()
            .catchError((Object e) => debugPrint('Vault check-in skipped: $e')),
      );
    } on Object catch (e) {
      debugPrint('Vault check-in skipped: $e');
    }
  }

  /// Day-1 / day-7 return buckets (only while sharing is on).
  void _noteOpen() {
    final b = ref.read(privacyControllerProvider).returnBucket();
    if (b != null)
      ref.read(analyticsProvider).track(AnalyticsEvent.appReturned(b));
  }

  /// In the background on open and resume: re-register reminders, fetch fresh
  /// prices and NAVs when a backend is configured (a no-op otherwise), store
  /// today's valuations. Never blocks the UI; failures keep the cache.
  /// Plans the card payment reminders again. Never throws.
  Future<void> _refreshCardDues() async {
    try {
      await ref.read(cardDueRemindersProvider)?.reschedule();
    } on Object catch (e) {
      debugPrint('Card due reminders skipped: $e');
    }
  }

  Future<void> _refreshWealth() async {
    unawaited(_refreshCardDues());
    try {
      final svc = ref.read(wealthServiceProvider);
      await svc.rescheduleReminders();
      await rescheduleHoldingReminders(ref);
      final inv = ref.read(investingServiceProvider);
      await inv.rescheduleBuyReminders();
      try {
        await ref.read(rescheduleSubscriptionRemindersProvider)();
      } on Object {
        // renewal reminders are best-effort
      }
      try {
        await ref
            .read(watchedOffersProvider.notifier)
            .reschedule(offers: await ref.read(welcomeOffersProvider.future));
      } on Object {
        // reminders for offers are best-effort
      }
      if (svc.prices.canFetch) {
        await inv.refreshPrices();
        await svc.prices.refresh();
        await svc.refreshNavs();
      }
      // Free public sources read on the phone (AMFI NAVs, end-of-day closes).
      // Throttled to every few hours, so repeated opens cost nothing.
      await ref.read(livePriceServiceProvider).refresh();
      await svc.recordValuations();
      if (mounted) invalidateWealth(ref);
    } on Object catch (e) {
      debugPrint('Wealth refresh skipped: $e');
    }
  }

  @override
  void dispose() {
    const MailTriggerPlatform().stop(_mailArrived);
    _confirmSub?.cancel();
    _dueSub?.cancel();
    _dueNoticeSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _router.routeInformationProvider.removeListener(_onRoute);
    _router.routerDelegate.removeListener(_onDelegate);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_trackFinger);
    _usageTimer?.cancel();
    coachOpen.removeListener(_onCoach);
    _modals.open.removeListener(_onModals);
    _session?.removeListener(_onSession);
    _router.dispose();
    _fabBack?.cancel();
    _fabHidden.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Budgets and the ledger follow a home currency switch (#599).
    refreshLedgerOnHomeSwitch(ref);
    // Keeps the backup change-watcher alive for the life of the app.
    ref.watch(backupSchedulerProvider);
    // Same for sync: the service watches local writes while it is alive.
    ref.watch(syncServiceProvider);
    ref.watch(householdSchedulerProvider);
    ref.watch(splitShareSchedulerProvider);
    // The Home Screen widget exists on Android and iOS; elsewhere there is
    // nothing to update (and tests run on the host, so this stays off there).
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      ref.watch(homeWidgetSyncProvider);
    }
    // The ledger can change under the app (leaving the demo, a restore):
    // start the new capture service and listen to the new pipeline.
    ref.listen(captureServiceProvider, (_, next) => unawaited(next.start()));
    ref.listen(ingestPipelineProvider, (_, next) => _wirePipeline(next));
    final mood = ref.watch(moodProvider);
    return MaterialApp.router(
      title: Env.appName,
      debugShowCheckedModeBanner: false,
      theme: PulseTheme.forMood(mood, dark: false),
      darkTheme: PulseTheme.forMood(mood, dark: true),
      themeMode: ref.watch(themeModeProvider),
      // A slow cross-fade so a change of mood is felt, not seen.
      themeAnimationDuration: const Duration(milliseconds: 700),
      themeAnimationCurve: Curves.easeInOut,
      routerConfig: _router,
      scaffoldMessengerKey: AutoSettleHost.messengerKey,
      builder: (context, child) => PhoneWidth(
        child: LockGate(
          child: ShakeHost(
            // The iOS number pad has no return key, so tapping anywhere outside
            // a field, or scrolling, must close the keyboard.
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              // Not a control: a screen reader should not offer the whole
              // screen as one unnamed button.
              excludeFromSemantics: true,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: AutoSettleHost(
                child: CaptureVerdictHost(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _onScroll,
                          child: ListenableBuilder(
                            listenable: Listenable.merge([
                              ref.read(sessionProvider),
                              _router.routeInformationProvider,
                              _shown,
                            ]),
                            builder: (context, _) {
                              final path = _shownPath;
                              final demo =
                                  ref.read(sessionProvider).demo &&
                                  path != Routes.makeItYours &&
                                  path != Routes.welcome;
                              return Column(
                                children: [
                                  if (demo) DemoBar(path: path),
                                  Expanded(
                                    key: const ValueKey('app_body'),
                                    child: MediaQuery.removePadding(
                                      context: context,
                                      removeTop: demo,
                                      child: child ?? const SizedBox.shrink(),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      ListenableBuilder(
                        listenable: Listenable.merge([
                          ref.read(sessionProvider),
                          _router.routeInformationProvider,
                          _shown,
                        ]),
                        builder: (context, _) {
                          final path = _shownPath;
                          final session = ref.read(sessionProvider);
                          // Sign-in and setup can show at any address (a
                          // redirect): no Add or Ask until the app is set up.
                          final settingUp =
                              !session.demo &&
                              (session.mustSignIn ||
                                  !session.onboarded ||
                                  !session.connected);
                          if (settingUp ||
                              _noAssistantOn.any(path.startsWith)) {
                            return const SizedBox.shrink();
                          }
                          return AssistantButton(
                            location: path,
                            modals: _modals.open,
                            hidden: _fabHidden,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How long after setup (and between later looks) before the one usage
/// question is asked, when Home is quiet.
@visibleForTesting
const usageAskDelay = Duration(milliseconds: 1500);

/// How long the page rests after a scroll before the "+" comes back.
const _fabReturnDelay = Duration(milliseconds: 450);

/// Screens where the floating assistant button would be in the way: the
/// first-run flow, sign-in, the tour and the films.
const _noAssistantOn = [
  Routes.welcome,
  Routes.onboarding,
  Routes.signIn,
  Routes.connect,
  Routes.setup,
  Routes.tour,
  Routes.filmIntro,
  Routes.filmPlus,
  Routes.restore,
  Routes.applePaySetup,
  Routes.captureGuide,
];
