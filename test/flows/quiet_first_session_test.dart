// Nothing opens by itself in the session in which Pulse is set up; the usage
// question comes on a later visit, once (#731).
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/analytics/privacy_controller.dart';
import 'package:pulse/core/session/visit_log.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/home/home_screen.dart';
import 'package:pulse/features/statements/locked_prompt.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _question = 'Help improve Pulse?';

/// A phone that keeps its storage between app starts.
class _Phone {
  final kv = MemoryKvStore();
  late final privacy = PrivacyController(kv);

  Future<SessionController> start(
    WidgetTester tester, {
    required bool setUp,
    double scale = 1,
  }) async {
    PulseTheme.useGoogleFonts = false;
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(750, 1334);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    // Walkthroughs and tips are other tickets.
    kv.data['tour.seen'] = '1';
    for (final k in ['home', 'budget', 'cards', 'splits', 'wealth']) {
      kv.data['coach.seen.$k'] = '1';
      kv.data['tips.seen.$k'] = '1';
    }
    final session = SessionController(
      onboarded: true,
      signedIn: true,
      connected: setUp,
    );
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          kvStoreProvider.overrideWithValue(kv),
          tourKvProvider.overrideWithValue(kv),
          privacyControllerProvider.overrideWithValue(privacy),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          sessionProvider.overrideWith((ref) => session),
        ],
        child: const PulseApp(),
      ),
    );
    await _wait(tester, 5);
    return session;
  }
}

Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('first session is quiet; the next start asks once, x$scale', (
      tester,
    ) async {
      final phone = _Phone();
      final session = await phone.start(tester, setUp: false, scale: scale);
      session.finishConnect();
      await _wait(tester, 10);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);

      await phone.start(tester, setUp: true, scale: scale);
      expect(find.text(_question), findsOneWidget);
      final no = find.text('No thanks');
      await tester.ensureVisible(no);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(no);
      await _wait(tester, 2);
      expect(find.text(_question), findsNothing);
      expect(phone.privacy.asked, isTrue);

      await phone.start(tester, setUp: true, scale: scale);
      expect(find.text(_question), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('left open: asked after half an hour away, not after a minute', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 7, 9);
    final prev = AppClock.source;
    AppClock.source = () => now;
    addTearDown(() => AppClock.source = prev);
    final phone = _Phone();
    (await phone.start(tester, setUp: false)).finishConnect();
    await _wait(tester, 3);
    void away(Duration d) {
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      now = now.add(d);
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
    }

    away(const Duration(minutes: 1));
    await _wait(tester, 4);
    expect(find.text(_question), findsNothing);
    away(const Duration(minutes: 45));
    await _wait(tester, 4);
    expect(find.text(_question), findsOneWidget);
  });

  testWidgets('statement sheets wait for the second visit too', (tester) async {
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final kv = MemoryKvStore();
    late bool may;
    Future<void> pump(VisitLog log) => tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          localDatabaseProvider.overrideWithValue(db),
          visitLogProvider.overrideWithValue(log),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (c, ref, _) {
              may = canAutoAsk(c, ref);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final first = VisitLog(kv);
    await first.start(setUp: false);
    await first.noteSetUp();
    await pump(first);
    expect(may, isFalse);
    final second = VisitLog(kv);
    await second.start(setUp: true);
    await pump(second);
    expect(may, isTrue);
  });
}
