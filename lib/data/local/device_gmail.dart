import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import '../../core/engine/receipts/receipt_source.dart' show gmailReadOnlyScope;
import '../../core/env/env.dart';
import '../../core/utils/app_clock.dart';
import '../api/api_exception.dart';
import '../statements.dart';
import 'database.dart';
import 'gmail_fill.dart' show GmailFillService;

/// Gmail read entirely on the phone (#492).
///
/// The person signs in to Google on this device and allows read-only Gmail.
/// Google keeps that grant on the phone; Pulse's server never sees a token,
/// an email or a statement. That keeps the server out of Google's restricted
/// scope rules (the yearly paid security assessment applies to servers that
/// can reach Gmail data).
///
/// What Pulse keeps is only the list of connected addresses, in the ledger
/// database, so a restored phone shows them and asks to sign in again.

/// One Google account signed in on this phone.
@immutable
class DeviceGoogleAccount {
  const DeviceGoogleAccount({required this.email, required this.userId});
  final String email;

  /// Google's stable id for the account, used to ask for its token silently.
  final String userId;
}

/// The Google sign-in on this phone, behind a seam so tests run without the
/// platform plugin.
abstract class GoogleAuthPort {
  /// Shows Google's account picker and the read-only Gmail consent. Null when
  /// the person closed it.
  Future<DeviceGoogleAccount?> signIn();

  /// A Gmail access token for [account] without showing anything, or null
  /// when Google needs the person to sign in again.
  Future<String?> token(DeviceGoogleAccount account);

  /// Takes back the Gmail permission of [account] at Google.
  Future<void> revoke(DeviceGoogleAccount account);
}

/// Google refused this account inside its own sheet: while the sign-in is
/// in Testing, only addresses on the project's Test users list get in.
class GoogleAccessDenied implements Exception {
  const GoogleAccessDenied();
}

/// Whether Google's error text says the account was refused (not a network
/// or setup problem): `access_denied`, "Access blocked", "not completed the
/// Google verification process".
bool isGoogleAccessDenied(String text) {
  final t = text.toLowerCase();
  return t.contains('access_denied') ||
      t.contains('access blocked') ||
      t.contains('access denied') ||
      t.contains('verification process') ||
      t.contains('developer-approved testers');
}

/// The client ids this build has for the phone's own Gmail sign-in, or null
/// when Gmail goes through the server (no id was built in, or a platform
/// without a native Google sign-in).
({String? clientId, String? serverClientId})? deviceGoogleClient({
  TargetPlatform? platform,
  bool web = kIsWeb,
  String iosClientId = Env.googleIosClientId,
  String webClientId = Env.googleWebClientId,
}) {
  if (web) return null;
  switch (platform ?? defaultTargetPlatform) {
    case TargetPlatform.iOS:
      if (iosClientId.isEmpty) return null;
      return (clientId: iosClientId, serverClientId: null);
    case TargetPlatform.android:
      if (webClientId.isEmpty) return null;
      return (clientId: null, serverClientId: webClientId);
    default:
      return null;
  }
}

/// [GoogleAuthPort] on the `google_sign_in` plugin.
class PluginGoogleAuth implements GoogleAuthPort {
  PluginGoogleAuth({this.clientId, this.serverClientId, Dio? dio})
    : _dio = dio ?? Dio();

  final String? clientId;
  final String? serverClientId;
  final Dio _dio;
  Future<void>? _ready;

  static const _scopes = [gmailReadOnlyScope];

  Future<void> _init() => _ready ??= () async {
    try {
      await GoogleSignIn.instance.initialize(
        clientId: clientId,
        serverClientId: serverClientId,
      );
    } on Object {
      _ready = null;
      rethrow;
    }
    // iOS keeps the last account in the Keychain; restoring it lets its
    // token refresh without a prompt. Android needs no restore (and could
    // show a sheet), so it is skipped there.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        await GoogleSignIn.instance.attemptLightweightAuthentication();
      } on Object {
        // Nothing to restore: the next read asks to sign in again.
      }
    }
  }();

  @override
  Future<DeviceGoogleAccount?> signIn() async {
    await _init();
    try {
      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: _scopes,
      );
      await account.authorizationClient.authorizeScopes(_scopes);
      return DeviceGoogleAccount(email: account.email, userId: account.id);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      if (isGoogleAccessDenied('${e.description ?? ''} ${e.details ?? ''}')) {
        throw const GoogleAccessDenied();
      }
      rethrow;
    }
  }

  @override
  Future<String?> token(DeviceGoogleAccount account) async {
    await _init();
    try {
      final t = await GoogleSignInPlatform.instance
          .clientAuthorizationTokensForScopes(
            ClientAuthorizationTokensForScopesParameters(
              request: AuthorizationRequestDetails(
                scopes: _scopes,
                userId: account.userId,
                email: account.email,
                promptIfUnauthorized: false,
              ),
            ),
          );
      return t?.accessToken;
    } on Object {
      // iOS forgets accounts other than the last one after a restart; Google
      // may also have dropped the grant. Either way: sign in again.
      return null;
    }
  }

  @override
  Future<void> revoke(DeviceGoogleAccount account) async {
    final t = await token(account);
    if (t == null) return;
    // Revoking this account's token ends its grant only; other connected
    // mailboxes keep theirs (the plugin's own disconnect revokes them all).
    await _dio.post<void>(
      'https://oauth2.googleapis.com/revoke',
      data: {'token': t},
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
  }
}

/// The phone's own Gmail connections: connect, list, read tokens, disconnect.
/// Same shapes as the server's (`EmailConnection`, `GmailAccess`), so the
/// bank-email fill, receipts and statements use it unchanged.
class DeviceGmail {
  DeviceGmail({
    required this.db,
    required this.auth,
    this.tokenLife = const Duration(minutes: 50),
  });

  final PulseDatabase db;
  final GoogleAuthPort auth;

  /// How long a token is reused. Google's last an hour; the plugin refreshes
  /// it when asked again.
  final Duration tokenLife;

  static const mailboxesKey = 'gmail.device.mailboxes';
  static const _prefix = 'device:';

  static String idFor(String email) => '$_prefix${email.toLowerCase()}';

  Future<List<_Mailbox>> _load() async {
    final raw = await db.setting(mailboxesKey);
    if (raw == null) return [];
    try {
      return [
        for (final m in jsonDecode(raw) as List)
          if (m is Map) _Mailbox.fromJson(m),
      ];
    } on Object {
      return [];
    }
  }

  Future<void> _save(List<_Mailbox> boxes) => db.putSetting(
    mailboxesKey,
    jsonEncode([for (final b in boxes) b.toJson()]),
  );

  /// Every connected mailbox, the first connected first.
  Future<List<EmailConnection>> connections() async => [
    for (final b in await _load())
      EmailConnection(
        id: idFor(b.email),
        email: b.email,
        status: b.status,
        lastSyncedAt: await _lastRead(b.email),
      ),
  ];

  Future<DateTime?> _lastRead(String email) async {
    final v = await db.setting(GmailFillService.syncedKey(email));
    return v == null ? null : DateTime.tryParse(v);
  }

  /// Signs in to Google on this phone and allows read-only Gmail. Null when
  /// the person closed Google's screen. Connecting an address that is already
  /// in (for example to sign in again) keeps its place and marks it active.
  Future<EmailConnection?> connect() async {
    final account = await auth.signIn();
    if (account == null) return null;
    final email = account.email.trim();
    final boxes = await _load();
    final i = boxes.indexWhere(
      (b) => b.email.toLowerCase() == email.toLowerCase(),
    );
    final box = _Mailbox(email: email, userId: account.userId);
    if (i >= 0) {
      boxes[i] = box;
    } else {
      boxes.add(box);
    }
    await _save(boxes);
    return EmailConnection(
      id: idFor(email),
      email: email,
      status: box.status,
      lastSyncedAt: await _lastRead(email),
    );
  }

  /// Stops reading a mailbox and takes back its Gmail permission at Google.
  /// What was already read stays. The address is removed even offline.
  /// Returns false when Google could not be reached to take the permission
  /// back, so the person can be told to remove it in their Google account.
  Future<bool> disconnect(String connectionId) async {
    final boxes = await _load();
    final gone = boxes.where((b) => idFor(b.email) == connectionId).toList();
    if (gone.isEmpty) return true;
    boxes.removeWhere((b) => idFor(b.email) == connectionId);
    await _save(boxes);
    var revoked = true;
    for (final b in gone) {
      try {
        await auth.revoke(b.account);
      } on Object {
        // Offline: Pulse no longer asks for this mailbox, but Google still
        // lists the permission until the person removes it there.
        revoked = false;
      }
    }
    return revoked;
  }

  /// A Gmail token for one mailbox. Throws the same `gmail_needs_reauth`
  /// error as the server when Google wants the person to sign in again, so
  /// the fill shows "Sign in to Gmail again".
  Future<GmailAccess?> access(String connectionId) async {
    final boxes = await _load();
    final i = boxes.indexWhere((b) => idFor(b.email) == connectionId);
    if (i < 0) return null;
    final box = boxes[i];
    final t = await auth.token(box.account);
    if (t == null) {
      if (box.status != 'needs_reauth') {
        boxes[i] = box.withStatus('needs_reauth');
        await _save(boxes);
      }
      throw const ApiException(
        message: 'Sign in to Gmail again.',
        statusCode: 409,
        code: 'gmail_needs_reauth',
      );
    }
    if (box.status != 'active') {
      boxes[i] = box.withStatus('active');
      await _save(boxes);
    }
    return GmailAccess(
      token: t,
      email: box.email,
      expiresAt: AppClock.now().add(tokenLife),
    );
  }
}

@immutable
class _Mailbox {
  const _Mailbox({
    required this.email,
    required this.userId,
    this.status = 'active',
  });

  factory _Mailbox.fromJson(Map<Object?, Object?> j) => _Mailbox(
    email: '${j['email'] ?? ''}',
    userId: '${j['user_id'] ?? ''}',
    status: '${j['status'] ?? 'active'}',
  );

  final String email;
  final String userId;

  /// `active` or `needs_reauth`, as the server reports them.
  final String status;

  DeviceGoogleAccount get account =>
      DeviceGoogleAccount(email: email, userId: userId);

  _Mailbox withStatus(String s) =>
      _Mailbox(email: email, userId: userId, status: s);

  Map<String, Object?> toJson() => {
    'email': email,
    'user_id': userId,
    'status': status,
  };
}
