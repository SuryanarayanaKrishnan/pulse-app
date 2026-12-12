import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/env/env.dart';

/// Where a sign-in email's link brings the person back: the app itself, not
/// the Supabase project's Site URL (which defaults to `http://localhost:3000`
/// and opens nothing on a phone).
///
/// Supabase only honours this when `pulse://login-callback` is in the
/// project's Redirect URLs (Authentication > URL Configuration). The app's
/// normal path is still the 6-digit code; this is what a link in the email
/// does, for example in the first "Confirm your email" message.
const authRedirectUrl = '${Env.urlScheme}://login-callback';

/// True for `pulse://login-callback?...` (and the path form some apps send).
bool isAuthCallbackLink(Uri u) =>
    u.scheme == Env.urlScheme &&
    (u.host == 'login-callback' || u.path == '/login-callback');

/// Turns a sign-in link into a session.
///
/// `supabase_flutter` usually does this on its own when the link arrives. The
/// router also hands the link here, in case the system gave it to the router
/// first: after a short wait, if there is still no session, the link is
/// exchanged here. Every failure is swallowed (an expired or already-used
/// link leaves the person on the sign-in screen, where the code still works).
Future<bool> completeAuthLink(
  Uri uri, {
  GoTrueClient? auth,
  Duration grace = const Duration(milliseconds: 1500),
}) async {
  if (!isAuthCallbackLink(uri)) return false;
  final GoTrueClient client;
  try {
    client = auth ?? Supabase.instance.client.auth;
  } catch (_) {
    return false; // Supabase is not set up in this build.
  }
  if (grace > Duration.zero) await Future<void>.delayed(grace);
  if (client.currentSession != null) return true;
  try {
    await client.getSessionFromUrl(uri);
  } catch (_) {}
  return client.currentSession != null;
}
