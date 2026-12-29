import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/backup/backup_state.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/privacy/reset_everything.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/settings/settings_screen.dart';

import '../qa/harness.dart';

void main() {
  group('what the erase warning says', () {
    test('with no backup, that it cannot be undone', () {
      final text = eraseWarning(const BackupState());
      expect(text, contains('cannot be undone'));
      expect(text, contains('keys that open them'));
    });

    test('with a cloud backup, its date and what restoring needs', () {
      final text = eraseWarning(
        BackupState(enabled: true, lastSuccess: DateTime.utc(2026, 12, 20, 9)),
      );
      expect(text, contains('Dec 20, 2026'));
      expect(text, contains('recovery phrase or passphrase'));
      expect(text, isNot(contains('cannot be undone')));
    });

    test('with a backup file, to keep that file', () {
      final text = eraseWarning(
        BackupState(
          enabled: true,
          destination: BackupDestination.file,
          lastSuccess: DateTime.utc(2026, 12, 20, 9),
        ),
      );
      expect(text, contains('keep that file'));
    });
  });

  group('Settings', () {
    late SessionController session;
    var restarted = false;

    setUp(() {
      restarted = false;
      appRestartHook = () async => restarted = true;
      session = SessionController(
        onboarded: true,
        signedIn: true,
        connected: true,
        store: MemoryKvStore(),
      );
    });
    tearDown(() => appRestartHook = null);

    Future<QaApp> open(WidgetTester tester) => launchApp(
      tester,
      data: QaData.empty,
      location: '/settings',
      session: session,
      textScale: 2.0,
      seed: (db) => db.putSetting('device.ai.askHistory', '["synthetic"]'),
    );

    Future<void> tapText(QaApp app, WidgetTester t, Key key) async {
      await t.scrollUntilVisible(find.byKey(key), 300);
      await t.ensureVisible(find.byKey(key));
      await t.pump();
      await t.tap(find.byKey(key));
      await app.settle(4);
    }

    testWidgets('Sign out keeps everything on this phone', (tester) async {
      final app = await open(tester);
      await qaGuard(app, () async {
        await tapText(app, tester, const Key('sign_out'));
        expect(find.text('Sign out?'), findsOneWidget);
        await tester.tap(find.byKey(const Key('sign_out_confirm')));
        await app.settle(6);

        expect(session.signedIn, isFalse);
        expect(session.connected, isTrue, reason: 'setup kept');
        expect(restarted, isFalse, reason: 'nothing erased, no restart');
        final kept = await app.real(
          () => app.db!.setting('device.ai.askHistory'),
        );
        expect(kept, '["synthetic"]');
      });
      await shutDown(tester);
    });

    testWidgets('Erase asks first and Cancel changes nothing', (tester) async {
      final app = await open(tester);
      await qaGuard(app, () async {
        await tapText(app, tester, const Key('erase_phone'));
        expect(find.text('Erase everything on this phone?'), findsOneWidget);
        expect(find.textContaining('cannot be undone'), findsOneWidget);
        await tester.tap(find.byKey(const Key('erase_cancel')));
        await app.settle(4);

        expect(session.signedIn, isTrue);
        expect(restarted, isFalse);
        final kept = await app.real(
          () => app.db!.setting('device.ai.askHistory'),
        );
        expect(kept, '["synthetic"]');
      });
      await shutDown(tester);
    });

    testWidgets('signed out, only Erase is offered', (tester) async {
      session = SessionController(
        onboarded: true,
        signedIn: false,
        connected: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      );
      final app = await open(tester);
      await qaGuard(app, () async {
        await tester.scrollUntilVisible(
          find.byKey(const Key('erase_phone')),
          300,
        );
        expect(find.byKey(const Key('sign_out')), findsNothing);
      });
      await shutDown(tester);
    });
  });
}
