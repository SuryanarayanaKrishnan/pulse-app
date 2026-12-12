import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthChangeEvent, AuthException, AuthState, Supabase;

import '../../core/analytics/analytics.dart';
import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../backup/auto_backup.dart';
import '../../backup/backup_providers.dart';
import '../../backup/restore_flow.dart' show formatWhen;
import '../../core/router/router.dart';
import '../splits/auto_settle.dart' show AutoSettleHost;
import '../demo/demo_mode.dart' show returnToDemo;
import 'session.dart';

import 'package:go_router/go_router.dart';

/// Plain wording for a failed sign-in step (never the raw exception).
String signInErrorText(Object e) {
  if (e is String) return e;
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    if (m.contains('rate') || m.contains('seconds') || e.statusCode == '429') {
      return 'Too many tries. Wait a minute and ask for a new code.';
    }
    if (m.contains('expired') || m.contains('invalid')) {
      return 'That code did not work or has expired. Ask for a new one.';
    }
    if (m.contains('timeout') ||
        m.contains('upstream') ||
        m.contains('sending') ||
        m.contains('smtp') ||
        (int.tryParse(e.statusCode ?? '') ?? 0) >= 500) {
      return 'We could not send the code right now. Try again in a minute.';
    }
    return e.message;
  }
  return 'Could not reach the sign-in service. Check your connection and try again.';
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;
  StreamSubscription<AuthState>? _authSub;

  /// Set once the sign-in is being finished, so the code path and a link
  /// arriving at the same time do not run it twice.
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    if (!Env.hasSupabase) return;
    try {
      final auth = Supabase.instance.client.auth;
      // A link in the sign-in email (pulse://login-callback) signs in without
      // the code. Finish the same way the code does.
      _authSub = auth.onAuthStateChange.listen((st) {
        if (st.event == AuthChangeEvent.signedIn && st.session != null) {
          _finishFromLink();
        }
      }, onError: (Object _) {});
      if (auth.currentSession != null) {
        // The link was already used before this screen opened (a cold start).
        WidgetsBinding.instance.addPostFrameCallback((_) => _finishFromLink());
      }
    } catch (_) {
      // Supabase not initialised (tests, previews).
    }
  }

  void _finishFromLink() {
    if (!mounted || _finishing || ref.read(sessionProvider).signedIn) return;
    unawaited(_done());
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  /// Signed in. Before the app opens: if this account has a backup and this
  /// phone is empty (a reinstall, a re-sideload, a new phone), bring the data
  /// back first, so the person sees their own numbers straight away. On a
  /// first sign-in, encrypted backup is switched on with nothing to set up.
  Future<void> _done() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await _finish();
    } finally {
      _finishing = false;
    }
  }

  Future<void> _finish() async {
    final a = ref.read(analyticsProvider);
    a.track(AnalyticsEvent.signupCompleted);
    a.track(AnalyticsEvent.onboardingStepCompleted('sign_in'));
    if (mounted) setState(() => _status = 'Looking for your backup...');
    final out = await runAutoBackupAfterSignIn(ref);
    if (!mounted) return;
    final s = ref.read(sessionProvider);
    switch (out.result) {
      case AutoBackupResult.restored:
        s
          ..finishOnboarding()
          ..signIn()
          ..finishConnect();
        final when = out.backupTime == null
            ? ''
            : ', up to ${formatWhen(out.backupTime!.toLocal(), DateTime.now())}';
        AutoSettleHost.messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text('Welcome back. Your data is restored$when.')),
        );
      case AutoBackupResult.needsSecret:
        s.signIn();
        // Sign-in done; the restore screen asks only for the phrase.
        context.go('${Routes.restore}?step=secret');
      default:
        s.signIn();
    }
  }

  String? _status;

  Future<void> _submit() async {
    final s = ref.read(sessionProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!_codeSent) {
        if (!_email.text.contains('@')) throw 'Enter a valid email';
        await s.requestEmailOtp(_email.text.trim());
        setState(() => _codeSent = true);
      } else {
        final ok = await s.verifyEmailOtp(
          _email.text.trim(),
          _code.text.trim(),
        );
        if (!ok) throw 'That code did not work';
        await _done();
      }
    } catch (e) {
      setState(() => _error = signInErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider).requestEmailOtp(_email.text.trim());
      if (mounted) setState(() => _error = 'New code sent. Check your inbox.');
    } catch (e) {
      if (mounted) setState(() => _error = signInErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final fromDemo = ref.read(sessionProvider).cameFromDemo;
    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.gutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 56),
                  Text(
                    fromDemo
                        ? 'Now make it\nyours'
                        : 'Welcome to\n${Env.appName}',
                    style: context.tt.displayLarge,
                  ),
                  const SizedBox(height: Space.md),
                  Text(
                    fromDemo
                        ? 'Sign in so your money is backed up and comes back on a new phone. Used Pulse before? Your data comes back too.'
                        : 'Sign in to see your money on autopilot.',
                    style: context.tt.bodyLarge!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 48),
                  TextField(
                    controller: _email,
                    enabled: !_codeSent,
                    keyboardType: TextInputType.emailAddress,
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    decoration: const InputDecoration(
                      hintText: 'Email address',
                      prefixIcon: Icon(Icons.mail_outline_rounded),
                    ),
                  ),
                  if (_codeSent) ...[
                    const SizedBox(height: Space.md),
                    TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: InputDecoration(
                        hintText: '6-digit code',
                        counterText: '',
                        prefixIcon: const Icon(Icons.password_rounded),
                        helperText: Env.hasSupabase
                            ? 'Check your inbox (and spam). It can take a minute.'
                            : 'Mock mode: any 6 digits work',
                      ),
                    ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!, style: TextStyle(color: c.negative)),
                    ),
                  if (_status != null && _busy)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _status!,
                        style: TextStyle(color: c.textSecondary),
                      ),
                    ),
                  const SizedBox(height: Space.lg),
                  PrimaryButton(
                    label: _codeSent
                        ? 'Verify and continue'
                        : 'Email me a code',
                    loading: _busy,
                    onPressed: _submit,
                  ),
                  if (!Env.hasSupabase) ...[
                    const SizedBox(height: Space.xl),
                    Row(
                      children: [
                        Expanded(child: Divider(color: c.border)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text('or', style: context.tt.bodySmall),
                        ),
                        Expanded(child: Divider(color: c.border)),
                      ],
                    ),
                    const SizedBox(height: Space.xl),
                    PrimaryButton(
                      label: 'Continue with Apple',
                      icon: Icons.apple,
                      secondary: true,
                      onPressed: _done,
                    ),
                    const SizedBox(height: Space.md),
                    PrimaryButton(
                      label: 'Continue with Google',
                      icon: Icons.g_mobiledata_rounded,
                      secondary: true,
                      onPressed: _done,
                    ),
                  ],
                  if (_codeSent) ...[
                    const SizedBox(height: Space.sm),
                    Column(
                      children: [
                        TextButton(
                          key: const Key('sign_in_change_email'),
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _codeSent = false;
                                  _code.clear();
                                  _error = null;
                                }),
                          child: const Text('Use a different email'),
                        ),
                        TextButton(
                          key: const Key('sign_in_resend'),
                          onPressed: _busy ? null : _resend,
                          child: const Text('Resend code'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: Space.md),
                  Center(
                    child: TextButton(
                      key: const Key('sign_in_not_now'),
                      onPressed: () => ref.read(sessionProvider).skipSignIn(),
                      child: const Text('Not now'),
                    ),
                  ),
                  if (fromDemo)
                    Center(
                      child: TextButton(
                        key: const Key('sign_in_back_to_demo'),
                        onPressed: _busy ? null : () => returnToDemo(ref),
                        child: const Text('Back to the demo'),
                      ),
                    ),
                  const SizedBox(height: Space.md),
                  Center(
                    child: Text(
                      'By continuing you agree to our Terms and Privacy Policy.',
                      style: context.tt.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
