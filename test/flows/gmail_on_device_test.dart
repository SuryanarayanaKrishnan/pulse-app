import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/network/cloud_access.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/device_gmail.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/settings/connections_screen.dart';
import 'package:pulse/features/statements/statement_actions.dart'
    show gmailTesterOnlyText;

/// Issue #492: Gmail connected and read on the phone. Google's sign-in runs
/// here, Pulse's server is never asked, and no Pulse account is needed.

class _Auth implements GoogleAuthPort {
  final revoked = <String>[];
  var signIns = 0;
  var denied = false;

  @override
  Future<DeviceGoogleAccount?> signIn() async {
    signIns++;
    if (denied) throw const GoogleAccessDenied();
    return const DeviceGoogleAccount(email: 'me@gmail.com', userId: 'u1');
  }

  @override
  Future<String?> token(DeviceGoogleAccount a) async => 'tok';

  @override
  Future<void> revoke(DeviceGoogleAccount a) async => revoked.add(a.email);
}

/// The server's Gmail route, counted: on-device mode must never use it.
class _Repo extends MockPulseRepository {
  _Repo() : super(latency: Duration.zero);
  var serverCalls = 0;

  @override
  Future<Uri?> startGmailConnect() async {
    serverCalls++;
    return null;
  }

  @override
  Future<List<EmailConnection>> emailConnections() async {
    serverCalls++;
    return const [];
  }

  @override
  Future<void> disconnectEmail(String connectionId) async => serverCalls++;
}

/// Lets the real database answer, then redraws (twice: once for the
/// provider, once for the screen).
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  testWidgets('connect and disconnect Gmail on the phone, no Pulse account', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final auth = _Auth();
    final repo = _Repo();
    final device = DeviceGmail(db: db, auth: auth);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          cloudAccessProvider.overrideWithValue(CloudAccess.signedOut),
          signedInEmailProvider.overrideWithValue(null),
          deviceGmailProvider.overrideWithValue(device),
        ],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: const ConnectionsScreen(),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    // Signed out of Pulse, the Gmail switch still works.
    expect(find.text(needsSignInTitle), findsNothing);
    await tester.tap(find.byKey(const Key('connection_gmail_switch')));
    await _settle(tester);

    expect(auth.signIns, 1);
    expect(find.text(mailboxTitle('me@gmail.com')), findsOneWidget);
    expect(find.text('Use a different email'), findsOneWidget);

    // Off again: the grant is taken back on the phone.
    await tester.tap(find.byKey(const Key('connection_gmail_switch')));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 5));

    expect(auth.revoked, ['me@gmail.com']);
    expect(await tester.runAsync(() => device.connections()), isEmpty);
    expect(repo.serverCalls, 0, reason: 'the server route is never used');
  });

  testWidgets('an address that is not a tester says so, not try again', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final auth = _Auth()..denied = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(_Repo()),
          cloudAccessProvider.overrideWithValue(CloudAccess.signedOut),
          signedInEmailProvider.overrideWithValue(null),
          deviceGmailProvider.overrideWithValue(
            DeviceGmail(db: db, auth: auth),
          ),
        ],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: const ConnectionsScreen(),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byKey(const Key('connection_gmail_switch')));
    await _settle(tester);
    expect(find.text(gmailTesterOnlyText), findsOneWidget);
    expect(
      await tester.runAsync(
        () async =>
            (await DeviceGmail(db: db, auth: auth).connections()).length,
      ),
      0,
    );
  });
}
