import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/api/api_exception.dart';
import 'package:pulse/features/auth/auth_link.dart';
import 'package:pulse/features/statements/statement_actions.dart'
    show gmailConnectErrorText;
import 'package:supabase_flutter/supabase_flutter.dart';

/// A sign-in client with just enough behaviour for the link exchange.
class _FakeAuth extends Fake implements GoTrueClient {
  _FakeAuth({this.signedInAlready = false, this.exchangeWorks = true});
  final bool signedInAlready;
  final bool exchangeWorks;
  final exchanged = <Uri>[];
  Session? _session;

  static Session _s() => Session(
    accessToken: 'synthetic-access',
    tokenType: 'bearer',
    user: const User(
      id: '00000000-0000-0000-0000-000000000001',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-12-12T00:00:00Z',
    ),
  );

  @override
  Session? get currentSession => signedInAlready ? _s() : _session;

  @override
  Future<AuthSessionUrlResponse> getSessionFromUrl(
    Uri originUrl, {
    bool storeSession = true,
  }) async {
    exchanged.add(originUrl);
    if (!exchangeWorks) throw const AuthException('Link expired');
    _session = _s();
    return AuthSessionUrlResponse(session: _session!, redirectType: null);
  }
}

void main() {
  group('sign-in email link (#150)', () {
    test('the email link comes back to the app, never localhost', () {
      expect(authRedirectUrl, 'pulse://login-callback');
      expect(authRedirectUrl, isNot(contains('localhost')));
    });

    test('recognises only the login callback link', () {
      expect(
        isAuthCallbackLink(Uri.parse('pulse://login-callback?code=abc')),
        isTrue,
      );
      expect(isAuthCallbackLink(Uri.parse('pulse:///login-callback')), isTrue);
      expect(isAuthCallbackLink(Uri.parse('pulse://gmail')), isFalse);
      expect(isAuthCallbackLink(Uri.parse('pulse://ingest?x=1')), isFalse);
      expect(
        isAuthCallbackLink(Uri.parse('http://localhost:3000/?code=abc')),
        isFalse,
      );
    });

    test('exchanges the link for a session', () async {
      final auth = _FakeAuth();
      final link = Uri.parse('pulse://login-callback?code=synthetic');
      expect(
        await completeAuthLink(link, auth: auth, grace: Duration.zero),
        isTrue,
      );
      expect(auth.exchanged, [link]);
    });

    test('does not exchange again when already signed in', () async {
      final auth = _FakeAuth(signedInAlready: true);
      final link = Uri.parse('pulse://login-callback?code=synthetic');
      expect(
        await completeAuthLink(link, auth: auth, grace: Duration.zero),
        isTrue,
      );
      expect(auth.exchanged, isEmpty);
    });

    test('an expired link fails quietly', () async {
      final auth = _FakeAuth(exchangeWorks: false);
      final link = Uri.parse('pulse://login-callback?error=expired');
      expect(
        await completeAuthLink(link, auth: auth, grace: Duration.zero),
        isFalse,
      );
    });

    test('other links are ignored', () async {
      final auth = _FakeAuth();
      expect(
        await completeAuthLink(
          Uri.parse('pulse://gmail?status=connected'),
          auth: auth,
          grace: Duration.zero,
        ),
        isFalse,
      );
      expect(auth.exchanged, isEmpty);
    });
  });

  group('Gmail connect errors (#170)', () {
    test('a server without Gmail set up gets plain words', () {
      final t = gmailConnectErrorText(
        const ApiException(
          message: 'Gmail integration is not configured (GOOGLE_CLIENT_ID/SECRET/REDIRECT_URI)',
          statusCode: 503,
          code: 'gmail_not_configured',
        ),
      );
      expect(t, contains('not switched on yet'));
      expect(t, isNot(contains('GOOGLE_')));
    });

    test('no connection, expired sign-in and other errors', () {
      expect(
        gmailConnectErrorText(
          const ApiException(message: 'x', isNetwork: true),
        ),
        contains('Check your connection'),
      );
      expect(
        gmailConnectErrorText(
          const ApiException(message: 'x', statusCode: 401),
        ),
        contains('Sign in again'),
      );
      expect(
        gmailConnectErrorText(
          const ApiException(message: 'Something specific', statusCode: 400),
        ),
        'Something specific',
      );
    });
  });
}
