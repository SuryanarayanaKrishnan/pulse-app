import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../capture/kv_store.dart';
import '../../core/env/env.dart';
import 'auth_link.dart';

/// App session state used by router redirects. Mock-friendly: when Supabase is
/// not configured, sign-in succeeds locally.
class SessionController extends ChangeNotifier {
  SessionController({
    bool? onboarded,
    bool? signedIn,
    bool? connected,
    this.demo = false,
    this.welcomed = true,
    this.introFilmPending = false,
    bool? requireSignIn,
    KvStore? store,
  }) : onboarded = onboarded ?? Env.devSkipOnboarding,
       signedIn = signedIn ?? Env.devSkipOnboarding,
       connected = connected ?? Env.devSkipOnboarding,
       requireSignIn = requireSignIn ?? Env.hasSupabase,
       // ignore: prefer_initializing_formals
       _store = store;

  bool onboarded;
  bool signedIn;
  bool connected;

  /// True while a new install is looking around the built-in demo household.
  /// The app shows sample money on the real screens and nothing is asked:
  /// no sign-in, no setup. Leaving it ([leaveDemo]) is the "Make it yours"
  /// step: sign-in, then the person's own (empty) ledger.
  bool demo;

  /// False until a new install has seen the welcome page that comes before
  /// the demo: what Pulse is, and that the money shown is made up (#214).
  /// True for everyone else, including people who were already in the demo
  /// before the welcome page existed.
  bool welcomed;

  /// True on a new install until the intro film (#676) has been watched to
  /// the end or skipped: the Welcome page plays it by itself only then.
  /// False for everyone else, including installs from before the film
  /// existed (no stored key), so it is never forced on an upgrade.
  bool introFilmPending;

  /// The app was opened by a link (a `pulse://` address). The Welcome page
  /// then does not start the film by itself: the link's own screen matters
  /// more. Not stored; it lasts until the app is closed.
  bool openedByLink = false;

  /// Set while the sign-in screen was reached by leaving the demo, so it can
  /// offer a way back before anything of the person's own exists.
  bool cameFromDemo = false;

  /// Where to go once the person has made the app theirs: the screen of the
  /// feature they tapped in the demo. Taken once by the router.
  String? _next;
  String? get pendingNext => _next;

  /// Sign-in only means something when there is a backend to sign in to. On
  /// device with no backend the app never asks for an account.
  final bool requireSignIn;

  /// A feature that needs an account asked for one while on device.
  bool _signInRequested = false;

  /// Sign-in blocks the app only when a backend needs it, or when a feature
  /// that needs an account asked for it.
  bool get mustSignIn =>
      !demo &&
      !signedIn &&
      (_signInRequested || (requireSignIn && !_signInSkipped));

  /// "Not now" on the sign-in screen: the app opens without an account (the
  /// shared features stay "available once you're signed in") and the screen
  /// is not shown again unless a feature asks for it. Remembered.
  bool _signInSkipped = false;

  /// True while a feature asked for sign-in from inside the app.
  bool get signInRequested => _signInRequested;

  /// Where the three steps are remembered, so a returning person is not taken
  /// through them again. Null in tests and previews.
  final KvStore? _store;

  static const _kOnboarded = onboardedKey;

  /// Stored keys other features read to tell an install that is already on
  /// its own money ('1' / not '1') from one still in the demo.
  static const onboardedKey = 'session.onboarded';
  static const demoKey = 'session.demo';
  static const _kSignedIn = 'session.signed_in';
  static const _kConnected = 'session.connected';
  static const _kSkipped = 'session.sign_in_skipped';
  static const _kDemo = demoKey;

  /// '0' from the first launch until the welcome page is passed, then '1'.
  /// Absent on installs from before the welcome page: those never see it.
  static const _kWelcomed = 'session.welcomed';

  /// '0' from a new install's first launch until the intro film is watched
  /// or skipped, then '1'. Absent on installs from before the film: those
  /// never have it played for them (the same pattern as [_kWelcomed]).
  static const introFilmKey = 'film.intro_seen';

  /// Reads the remembered steps. A storage failure leaves the defaults.
  static Future<SessionController> load(
    KvStore store, {
    bool? requireSignIn,
  }) async {
    var o = Env.devSkipOnboarding,
        s = Env.devSkipOnboarding,
        c = Env.devSkipOnboarding;
    var skipped = false;
    String? demo;
    String? welcomed;
    String? introFilm;
    var readOk = false;
    try {
      skipped = await store.read(_kSkipped) == '1';
      o = o || await store.read(_kOnboarded) == '1';
      s = s || await store.read(_kSignedIn) == '1';
      c = c || await store.read(_kConnected) == '1';
      demo = await store.read(_kDemo);
      welcomed = await store.read(_kWelcomed);
      introFilm = await store.read(introFilmKey);
      readOk = true;
    } catch (_) {}
    // A brand-new install (nothing remembered at all) opens on the demo. Once
    // the demo is left, `session.demo` is '0' and it never comes back.
    final firstRun = readOk && !o && !s && !c && !skipped && demo == null;
    final inDemo = demoOnFirstRun && (demo == '1' || firstRun);
    // The welcome page shows on a new install, and again if the app was
    // closed on it before it was passed.
    final welcome = inDemo && (firstRun || welcomed == '0');
    final session = SessionController(
      onboarded: o,
      signedIn: s,
      connected: c,
      demo: inDemo,
      welcomed: !welcome,
      // Only a new install (or one closed before the film was over) plays
      // it by itself. A missing key is an install from before the film.
      introFilmPending: firstRun || introFilm == '0',
      requireSignIn: requireSignIn,
      store: store,
    ).._signInSkipped = skipped;
    if (firstRun && inDemo) {
      session._remember(_kDemo, true);
      store.write(_kWelcomed, '0').catchError((Object _) {});
    }
    if (firstRun) {
      store.write(introFilmKey, '0').catchError((Object _) {});
    }
    return session;
  }

  /// The demo opens a new install unless this build has no own ledger to go
  /// back to (the DEMO_DATA preview) or skips first-run steps (dev builds).
  static bool get demoOnFirstRun => !Env.demoData && !Env.devSkipOnboarding;

  /// Leaves the demo for the person's own money. Setup comes next; [next] is
  /// the screen of the feature they tapped, opened when setup is finished or
  /// put off with Later.
  void leaveDemo({String? next}) {
    if (!demo) return;
    demo = false;
    cameFromDemo = true;
    onboarded = true;
    _remember(_kOnboarded, true);
    if (!welcomed) {
      welcomed = true;
      _remember(_kWelcomed, true);
    }
    _store?.write(_kDemo, '0').catchError((Object _) {});
    // Setup always comes first (surya, 2026-12-07: "the first thing a budget
    // app should do is make me set up"). The tapped feature opens after it.
    if (next != null) _next = next;
    notifyListeners();
  }

  /// Past the welcome page: it is not shown again.
  void finishWelcome() {
    if (welcomed) return;
    welcomed = true;
    _remember(_kWelcomed, true);
    notifyListeners();
  }

  /// The intro film was watched to the end or skipped: it is not played
  /// by itself again.
  void finishIntroFilm() {
    if (!introFilmPending) return;
    introFilmPending = false;
    _remember(introFilmKey, true);
  }

  /// The app was opened by a `pulse://` link (see [openedByLink]).
  void noteOpenedByLink() => openedByLink = true;

  /// Back to the demo from the sign-in screen, before anything of the
  /// person's own was set up.
  void backToDemo() {
    if (demo || signedIn) return;
    demo = true;
    cameFromDemo = false;
    onboarded = false;
    connected = false;
    _next = null;
    _remember(_kOnboarded, false);
    _remember(_kConnected, false);
    _remember(_kDemo, true);
    notifyListeners();
  }

  /// The feature screen to open now that setup is done, once.
  String? takeNext() {
    final n = _next;
    _next = null;
    return n;
  }

  void _remember(String key, bool on) {
    final st = _store;
    if (st == null) return;
    (on ? st.write(key, '1') : st.remove(key)).catchError((Object _) {});
  }

  void finishOnboarding() {
    onboarded = true;
    _remember(_kOnboarded, true);
    notifyListeners();
  }

  void signIn() {
    cameFromDemo = false;
    signedIn = true;
    _signInRequested = false;
    _signInSkipped = false;
    _remember(_kSkipped, false);
    _remember(_kSignedIn, true);
    notifyListeners();
  }

  /// Opens the sign-in screen from inside the app (a feature that needs a
  /// Pulse account). Keeps the connect step done, so signing in returns home,
  /// or to [next], the screen that asked.
  void requestSignIn({String? next}) {
    if (next != null) _next = next;
    signedIn = false;
    _signInRequested = true;
    notifyListeners();
  }

  /// Leaves the sign-in screen without an account.
  void skipSignIn() {
    cameFromDemo = false;
    _signInRequested = false;
    _signInSkipped = true;
    _remember(_kSkipped, true);
    notifyListeners();
  }

  void finishConnect() {
    connected = true;
    _remember(_kConnected, true);
    notifyListeners();
  }

  /// Signs out of the Pulse account. [keepSetup] (Settings > Sign out) keeps
  /// the steps already done, since everything on this phone stays; erasing
  /// the phone forgets them too.
  Future<void> signOut({bool keepSetup = false}) async {
    if (Env.hasSupabase) {
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}
    }
    signedIn = false;
    _remember(_kSignedIn, false);
    if (!keepSetup) {
      connected = false;
      _remember(_kConnected, false);
    }
    notifyListeners();
  }

  /// Sends an email OTP via Supabase, or no-ops in mock mode.
  Future<void> requestEmailOtp(String email) async {
    if (!Env.hasSupabase) return;
    // A request that never answers must end in an error the person can act
    // on, not a spinner that runs for ten minutes.
    await Supabase.instance.client.auth
        .signInWithOtp(email: email, emailRedirectTo: authRedirectUrl)
        .timeout(authTimeout);
  }

  /// Verifies the OTP. Mock mode accepts any 6-digit code.
  Future<bool> verifyEmailOtp(String email, String code) async {
    if (!Env.hasSupabase) return code.length == 6;
    final res = await Supabase.instance.client.auth
        .verifyOTP(email: email, token: code, type: OtpType.email)
        .timeout(authTimeout);
    return res.session != null;
  }
}

/// How long a sign-in request may take before it is reported as failed.
const authTimeout = Duration(seconds: 20);

final sessionProvider = Provider<SessionController>((ref) {
  final s = SessionController();
  ref.onDispose(s.dispose);
  return s;
});

/// The email this person signed in to Pulse with, as a provider so screens
/// can be shown with one in tests.
final signedInEmailProvider = Provider<String?>((ref) => signedInEmail());

/// The email this person signed in with, or null when not signed in.
String? signedInEmail() {
  if (!Env.hasSupabase) return null;
  try {
    final e = Supabase.instance.client.auth.currentUser?.email;
    return (e == null || e.isEmpty) ? null : e;
  } catch (_) {
    return null;
  }
}
