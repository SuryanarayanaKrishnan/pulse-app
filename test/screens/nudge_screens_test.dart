// Renders Home with each kind of discovery card to PNG at 390x844: a cap
// nearly used (light and dark), the Household nudge, a "Did you know"
// spotlight and a free person's Ask card ("Part of Pulse Plus"). Skipped
// unless SCREENS_DIR is set, so it never touches the normal test run:
//
//   SCREENS_DIR=/mnt/project-files/pulse-overnight/screens/discovery \
//     flutter test test/screens/nudge_screens_test.dart
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pulse/capture/auto_capture_state.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/budget_plan_service.dart';
import 'package:pulse/data/cap_providers.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/overrun_providers.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/capture/auto_capture_card.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/onboarding/setup_steps.dart';
import 'package:pulse/features/tour/intro/areas/home.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';
import 'package:pulse/features/tour/intro/intro_signals.dart';
import 'package:pulse/features/tour/nudges.dart';
import 'package:pulse/features/tour/tour_progress.dart';

final _dir = Platform.environment['SCREENS_DIR'];

Future<void> _loadFonts() async {
  Future<ByteData> bytes(String path) async =>
      ByteData.sublistView(await File(path).readAsBytes());

  const inter = '/usr/share/fonts/opentype/inter';
  final text = FontLoader('PulseInter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    text.addFont(bytes('$inter/Inter-$w.otf'));
  }
  await text.load();
  final root =
      Platform.environment['FLUTTER_ROOT'] ?? '/home/claude/sdk/flutter';
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      bytes(
        '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
    );
  await icons.load();
}

const _cap = NudgeSignals(
  hasCards: true,
  hasStatements: true,
  inHousehold: false,
  capNear: CapNearSignal(
    cardId: 'sib',
    title: 'SIB Cashback',
    cycle: '2026-12-01',
  ),
);
const _household = NudgeSignals(
  hasCards: true,
  hasStatements: true,
  inHousehold: false,
  splitPayments60d: 3,
);

/// The "Did you know" cards (their intros are spotlights).
final _spotlights = {
  for (final i in homeIntros)
    if (i.spotlight) i.id,
};

/// The real environment, on the person's own ledger (a widget test has no
/// database, which reads as sample data, where no intro shows).
class _OwnLedger extends LiveIntroEnvironment {
  _OwnLedger(super.ref);
  @override
  bool get sampleData => false;
}

const _spotlight = NudgeSignals(
  hasCards: true,
  hasStatements: true,
  hasSalary: true,
  inHousehold: true,
);

void main() {
  // The bottom button's one-time coach is not part of these pictures.
  setUpAll(
    () => SharedPreferences.setMockInitialValues({
      'quick_button_coach_seen': true,
    }),
  );
  final cases = [
    ('cap_near', _cap, false),
    ('cap_near', _cap, true),
    ('household', _household, false),
    ('did_you_know', _spotlight, false),
    ('ask_plus', _spotlight, false),
  ];
  for (final (name, signals, dark) in cases) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('nudge $name ($mode)', (tester) async {
      await tester.runAsync(_loadFonts);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/sensors/accelerometer'),
        (_) async => null,
      );
      PulseTheme.useGoogleFonts = false;
      PulseTheme.testFontFamily = 'PulseInter';
      addTearDown(() => PulseTheme.testFontFamily = null);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final kv = MemoryKvStore()..data['tour.seen'] = '1';
      for (final t in TipTab.values) {
        kv.data['tips.seen.${t.key}'] = '1';
      }
      for (final s in CoachScreen.values) {
        kv.data[CoachProgressController.keyOf(s)] = '1';
      }
      if (name == 'ask_plus') {
        // Every card ahead of Ask already found: a free person's Ask card.
        for (final n in nudges.takeWhile((n) => n.id != 'ask_pulse')) {
          kv.data['nudge.rec.${n.id}'] = const NudgeRecord()
              .shown(0)
              .tap()
              .encode();
        }
      }
      if (name == 'did_you_know') {
        // Every queue card already found: only a spotlight is left.
        for (final n in nudges) {
          if (!_spotlights.contains(nudgeIntroId(n.id))) {
            kv.data['nudge.rec.${n.id}'] = const NudgeRecord()
                .shown(0)
                .tap()
                .encode();
          }
        }
      }
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(
            overrides: [
              tourKvProvider.overrideWithValue(kv),
              repositoryProvider.overrideWithValue(
                MockPulseRepository(latency: Duration.zero),
              ),
              analyticsProvider.overrideWithValue(NoopAnalytics()),
              kvStoreProvider.overrideWithValue(MemoryKvStore()),
              sessionProvider.overrideWith(
                (ref) => SessionController(
                  onboarded: true,
                  signedIn: true,
                  connected: true,
                ),
              ),
              // Only the discovery card in Today's slot.
              setupProgressProvider.overrideWith(
                (ref) async => const SetupProgress([]),
              ),
              autoCaptureCardProvider.overrideWith(
                (ref) async => AutoCaptureCardState.none,
              ),
              overrunReportProvider.overrideWith(
                (ref) async => OverrunReport.empty,
              ),
              nudgeSignalsProvider.overrideWithValue(signals),
              introEnvironmentProvider.overrideWith(_OwnLedger.new),
              introOwnLedgerProvider.overrideWithValue(true),
              // A spotlight waits behind the cap card; the cap nudge
              // replaces it for one open.
              if (name == 'did_you_know' || name == 'ask_plus')
                capWatchProvider.overrideWith((ref) async => []),
            ],
            child: const PulseApp(),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final card = find.byKey(const Key('nudge_card'));
      await tester.scrollUntilVisible(
        card,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // Bring it up to the middle of the screen.
      unawaited(Scrollable.ensureVisible(tester.element(card), alignment: 0.5));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(card, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        final f = File('$_dir/nudge_$name-$mode.png');
        await f.create(recursive: true);
        await f.writeAsBytes(data!.buffer.asUint8List());
      });
    }, skip: _dir == null);
  }
}
