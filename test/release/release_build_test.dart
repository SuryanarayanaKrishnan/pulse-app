import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/bugreport/settings.dart';
import 'package:pulse/core/env/env.dart';
import 'package:pulse/core/log/release_logging.dart';
import 'package:pulse/core/network/connection_errors.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/voice/offline_voice_recognizer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../qa/harness.dart';

/// Release builds: quiet console, developer switches off, beta tools only
/// where asked for, nothing decided from Dart type names.
void main() {
  tearDown(() {
    Env.debugReleaseOverride = null;
    Env.debugBetaOverride = null;
  });

  group('console', () {
    test('a release build swaps debugPrint for one that prints nothing', () {
      final before = debugPrint;
      addTearDown(() => debugPrint = before);
      final printed = <String?>[];
      debugPrint = (m, {wrapWidth}) => printed.add(m);

      quietConsoleInRelease(release: false);
      debugPrint('kept in debug');
      expect(printed, ['kept in debug']);

      quietConsoleInRelease(release: true);
      expect(debugPrint, same(silentDebugPrint));
      debugPrint('dropped in release');
      expect(printed, ['kept in debug']);
    });

    test('main() quiets the console before anything else runs', () {
      final src = File('lib/main.dart').readAsStringSync();
      final body = src.substring(src.indexOf('Future<void> main() async {'));
      expect(
        body.indexOf('quietConsoleInRelease();'),
        lessThan(body.indexOf('WidgetsFlutterBinding.ensureInitialized();')),
      );
    });

    test('the voice log line never carries the words that were said', () {
      final line = voiceReadSummary(2.4, true, 'paid Sample Cafe forty', [
        'paid sample cafe 40',
      ]);
      expect(line, isNot(contains('Sample')));
      expect(line, isNot(contains('forty')));
      expect(line, isNot(contains('40')));
      expect(line, contains('2.4 s'));
      expect(line, contains('1 other reading'));
      expect(
        voiceReadSummary(0.0, false, '', const []),
        contains('no main reading, 0 other readings'),
      );
    });

    test('the recogniser prints the words in debug builds only', () {
      final src = File('lib/features/voice/offline_voice_recognizer.dart')
          .readAsStringSync();
      expect(src, contains('debugPrint(voiceReadSummary('));
      final words = src.indexOf(r'heard "$text"');
      expect(words, greaterThan(0));
      final guard = src.lastIndexOf('if (kDebugMode) {', words);
      expect(guard, greaterThan(0));
      expect(
        src.substring(guard, words).contains('}'),
        isFalse,
        reason: 'the words line must sit inside if (kDebugMode)',
      );
    });

    test('the background task isolate is quiet in release too', () {
      final src = File('lib/backup/background.dart').readAsStringSync();
      final body = src.substring(src.indexOf('void backupCallbackDispatcher'));
      expect(
        body.indexOf('quietConsoleInRelease();'),
        lessThan(body.indexOf('Workmanager().executeTask(')),
      );
    });

    test('statement samples draw their digits from a secure source', () {
      expect(
        File('lib/core/engine/statement_mask.dart').readAsStringSync(),
        allOf(contains('Random.secure()'), isNot(contains('?? Random();'))),
      );
    });
  });

  group('developer switches', () {
    test('are honoured in debug and ignored in a release build', () {
      expect(Env.devOnly(true), isTrue);
      expect(Env.devOnly(false), isFalse);
      Env.debugReleaseOverride = true;
      expect(Env.isRelease, isTrue);
      expect(Env.devOnly(true), isFalse);
      expect(Env.devSkipOnboarding, isFalse);
      expect(Env.devAuthEnabled, isFalse);
    });

    test('a release build starts with onboarding, sign-in and connect', () {
      Env.debugReleaseOverride = true;
      final s = SessionController(requireSignIn: false);
      addTearDown(s.dispose);
      expect(s.onboarded, isFalse);
      expect(s.signedIn, isFalse);
      expect(s.connected, isFalse);
    });

    test('explicit session values still win over the default', () {
      final s = SessionController(
        onboarded: true,
        signedIn: true,
        connected: false,
        requireSignIn: false,
      );
      addTearDown(s.dispose);
      expect(s.onboarded, isTrue);
      expect(s.signedIn, isTrue);
      expect(s.connected, isFalse);
    });
  });

  group('beta tools', () {
    test('follow the build type, BETA_BUILD and STORE_BUILD', () {
      bool beta({required bool release, bool? define, bool store = false}) =>
          Env.resolveBetaBuild(
            release: release,
            betaDefined: define != null,
            betaDefine: define ?? false,
            storeBuild: store,
          );

      // Debug and profile: on unless asked otherwise.
      expect(beta(release: false), isTrue);
      expect(beta(release: false, define: false), isFalse);
      // Release: only with BETA_BUILD=true (the tester defines file).
      expect(beta(release: true), isFalse);
      expect(beta(release: true, define: true), isTrue);
      expect(beta(release: true, define: false), isFalse);
      // STORE_BUILD always wins.
      expect(beta(release: true, define: true, store: true), isFalse);
      expect(beta(release: false, store: true), isFalse);
    });

    test('tests run as a beta build, as before', () {
      expect(Env.betaBuild, isTrue);
    });

    test('without beta tools, shake to report stays off', () async {
      SharedPreferences.setMockInitialValues({'bugreport.shake': true});
      Env.debugBetaOverride = false;
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(shakeEnabledProvider), isFalse);
      await c.read(shakeEnabledProvider.notifier).set(true);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(shakeEnabledProvider), isFalse);
    });

    testWidgets('a store build leaves Settings > Beta tools out', (
      tester,
    ) async {
      PulseTheme.useGoogleFonts = false;
      Env.debugBetaOverride = false;
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/settings/help',
      );
      await qaGuard(app, () async {
        expect(find.byKey(const Key('settings_tour_disclosure')), findsOneWidget);
        expect(find.text('Beta tools'), findsNothing);
        expect(find.byKey(const Key('settings_shake_switch')), findsNothing);
        expect(find.byKey(const Key('settings_report_bug')), findsNothing);
        expect(tester.takeException(), isNull);
      });
      await shutDown(tester);
    });
  });

  group('connection errors', () {
    test('are recognised by type, not by type name', () {
      expect(isConnectionProblem(const SocketException('down')), isTrue);
      expect(isConnectionProblem(TimeoutException('slow')), isTrue);
      expect(isConnectionProblem(const HandshakeException('tls')), isTrue);
      expect(isConnectionProblem(_FakeHttpClientError()), isTrue);
      expect(isConnectionProblem(StateError('other')), isFalse);
      expect(isConnectionProblem(const FormatException('bad')), isFalse);
    });

    test('no code decides from runtimeType.toString()', () {
      final offenders = <String>[];
      final decision = RegExp(
        r'runtimeType\.toString\(\)\s*\.\s*(contains|startsWith|endsWith)|'
        r'runtimeType\.toString\(\);\s*\n\s*if',
      );
      for (final f in Directory('lib').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (decision.hasMatch(f.readAsStringSync())) offenders.add(f.path);
      }
      expect(offenders, isEmpty, reason: 'breaks under --obfuscate');
    });
  });
}

/// Stands in for `package:http`'s ClientException, whose toString starts
/// with its own name.
class _FakeHttpClientError implements Exception {
  @override
  String toString() => 'ClientException: Connection closed';
}
