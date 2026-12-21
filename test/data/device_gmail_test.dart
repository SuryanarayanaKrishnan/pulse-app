import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/api/api_exception.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/device_gmail.dart';
import 'package:pulse/data/local/gmail_fill.dart';

/// Google's sign-in on the phone, faked: who signs in next, which accounts
/// still have a grant, and which were revoked.
class _Auth implements GoogleAuthPort {
  DeviceGoogleAccount? next;
  final granted = <String>{};
  final revoked = <String>[];

  @override
  Future<DeviceGoogleAccount?> signIn() async {
    final a = next;
    if (a != null) granted.add(a.userId);
    return a;
  }

  @override
  Future<String?> token(DeviceGoogleAccount a) async =>
      granted.contains(a.userId) ? 'tok-${a.userId}' : null;

  bool offline = false;

  @override
  Future<void> revoke(DeviceGoogleAccount a) async {
    if (offline) throw StateError('offline');
    granted.remove(a.userId);
    revoked.add(a.email);
  }
}

void main() {
  late PulseDatabase db;
  late _Auth auth;
  late DeviceGmail gmail;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    auth = _Auth();
    gmail = DeviceGmail(db: db, auth: auth);
  });

  const me = DeviceGoogleAccount(email: 'Me@gmail.com', userId: 'u1');
  const work = DeviceGoogleAccount(email: 'bills@gmail.com', userId: 'u2');

  test('connecting on the phone lists the mailbox as active', () async {
    auth.next = me;
    final c = await gmail.connect();
    expect(c!.email, 'Me@gmail.com');
    expect(c.active, isTrue);
    final all = await gmail.connections();
    expect(all.map((c) => c.email), ['Me@gmail.com']);
    expect(all.single.id, DeviceGmail.idFor('me@gmail.com'));
  });

  test('closing Google\'s screen connects nothing', () async {
    auth.next = null;
    expect(await gmail.connect(), isNull);
    expect(await gmail.connections(), isEmpty);
  });

  test('a second mailbox is added, the same one again is not', () async {
    auth.next = me;
    await gmail.connect();
    auth.next = work;
    await gmail.connect();
    auth.next = me;
    await gmail.connect();
    expect((await gmail.connections()).map((c) => c.email), [
      'Me@gmail.com',
      'bills@gmail.com',
    ]);
  });

  test('a token comes from the phone, never the server', () async {
    auth.next = me;
    final c = (await gmail.connect())!;
    final a = await gmail.access(c.id);
    expect(a!.token, 'tok-u1');
    expect(a.email, 'Me@gmail.com');
    expect(a.expiresAt.isAfter(DateTime.now()), isTrue);
  });

  test(
    'a lost grant asks to sign in again, and signing in clears it',
    () async {
      auth.next = me;
      final c = (await gmail.connect())!;
      auth.granted.clear();
      await expectLater(
        gmail.access(c.id),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'gmail_needs_reauth',
          ),
        ),
      );
      expect((await gmail.connections()).single.active, isFalse);
      auth.next = me;
      await gmail.connect();
      expect((await gmail.connections()).single.active, isTrue);
      expect((await gmail.access(c.id))!.token, 'tok-u1');
    },
  );

  test('disconnecting revokes that mailbox only', () async {
    auth.next = me;
    final a = (await gmail.connect())!;
    auth.next = work;
    final b = (await gmail.connect())!;
    await gmail.disconnect(a.id);
    expect(auth.revoked, ['Me@gmail.com']);
    expect((await gmail.connections()).map((c) => c.id), [b.id]);
    expect((await gmail.access(b.id))!.token, 'tok-u2');
    expect(await gmail.access(a.id), isNull);
  });

  test('offline, the mailbox still goes and the caller is told', () async {
    auth.next = me;
    final a = (await gmail.connect())!;
    auth.offline = true;
    expect(await gmail.disconnect(a.id), isFalse);
    expect(await gmail.connections(), isEmpty);
    auth.offline = false;
    auth.next = work;
    final b = (await gmail.connect())!;
    expect(await gmail.disconnect(b.id), isTrue);
  });

  test('last read time comes from the bank-email fill mark', () async {
    auth.next = me;
    await gmail.connect();
    await db.putSetting(
      GmailFillService.syncedKey('Me@gmail.com'),
      DateTime.utc(2026, 12, 1).toIso8601String(),
    );
    expect(
      (await gmail.connections()).single.lastSyncedAt,
      DateTime.utc(2026, 12, 1),
    );
  });

  test('Google refusing a non-tester is told apart from other errors', () {
    expect(
      isGoogleAccessDenied(
        'Error 403: access_denied. Pulse has not completed '
        'the Google verification process',
      ),
      isTrue,
    );
    expect(isGoogleAccessDenied('Access blocked: Pulse'), isTrue);
    expect(isGoogleAccessDenied('Network error'), isFalse);
    expect(isGoogleAccessDenied(''), isFalse);
  });

  group('which builds read Gmail on the phone', () {
    test('iOS with its client id', () {
      final c = deviceGoogleClient(
        platform: TargetPlatform.iOS,
        web: false,
        iosClientId: 'ios.apps.googleusercontent.com',
        webClientId: '',
      );
      expect(c?.clientId, 'ios.apps.googleusercontent.com');
      expect(c?.serverClientId, isNull);
    });

    test('Android with the web client as server client', () {
      final c = deviceGoogleClient(
        platform: TargetPlatform.android,
        web: false,
        iosClientId: '',
        webClientId: 'web.apps.googleusercontent.com',
      );
      expect(c?.serverClientId, 'web.apps.googleusercontent.com');
    });

    test('no id built in, or the web: the server route stays', () {
      expect(
        deviceGoogleClient(
          platform: TargetPlatform.iOS,
          web: false,
          iosClientId: '',
          webClientId: 'x',
        ),
        isNull,
      );
      expect(
        deviceGoogleClient(
          platform: TargetPlatform.android,
          web: true,
          iosClientId: 'x',
          webClientId: 'x',
        ),
        isNull,
      );
    });
  });
}
