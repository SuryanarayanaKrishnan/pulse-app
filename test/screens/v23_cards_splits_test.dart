// Renders the catch-up screens (card suggestions, splits)
// to PNG at 390x844, light and dark. Skipped unless SCREENS_DIR is set:
//
//   SCREENS_DIR=/mnt/project-files/screens/v23 flutter test test/screens/v23_cards_splits_test.dart
@TestOn('vm')
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/bugreport/shake_detector.dart';
import 'package:pulse/bugreport/shake_host.dart';
import 'package:pulse/capture/capture_config.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/capture/captured_event.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/cards/best_moves_strip.dart';
import 'package:pulse/features/cards/combo_widgets.dart';
import 'package:pulse/core/widgets/widgets.dart';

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
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      bytes(
        '${Platform.environment['FLUTTER_ROOT'] ?? '/home/user/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
    );
  await icons.load();
  final display = File('assets/fonts/Fraunces_600SemiBold.ttf');
  if (display.existsSync()) {
    final f = FontLoader('PulseDisplay')..addFont(bytes(display.path));
    await f.load();
  }
}

class _Inbox implements CapturePlatform {
  @override
  bool get supported => true;
  @override
  Stream<void> get onPending => const Stream.empty();
  @override
  Future<CaptureStatus> status() async =>
      const CaptureStatus(supported: true, smsReceive: true, smsRead: true);
  @override
  Future<CaptureStatus> requestSmsPermissions() => status();
  @override
  Future<void> openNotificationAccessSettings() async {}
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<void> configure(CaptureConfig config) async {}
  @override
  Future<int> backfillSms({required int days}) async => 23;
  @override
  Future<List<InboxMessage>> recentMessages({int days = 30}) async => [
    InboxMessage(
      sender: 'NEWBANK',
      body: 'Purchase of AED 28.00 at BEAN & LEAF with Credit Card *1156. Avl limit AED 18,420.00',
      at: DateTime(2026, 11, 24, 9, 14),
    ),
    InboxMessage(
      sender: 'NEWBANK',
      body: 'Your Debit Card ending 4821 was used for AED 86.40 at FRESHMART on 23/11',
      at: DateTime(2026, 11, 23, 18, 2),
    ),
  ];
  @override
  Future<List<CapturedEvent>> peekPending() async => const [];
  @override
  Future<void> ackPending(List<String> ids) async {}
}

void main() {
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('v23 cards and splits screens ($mode)', (tester) async {
      await tester.runAsync(_loadFonts);
      await tester.runAsync(
        () => rootBundle.loadString('assets/catalog/combos.json'),
      );
      AppClock.source = () => DateTime(2026, 11, 25, 10);
      addTearDown(() => AppClock.source = DateTime.now);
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
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(
            overrides: [
              repositoryProvider.overrideWithValue(
                MockPulseRepository(latency: Duration.zero),
              ),
              analyticsProvider.overrideWithValue(NoopAnalytics()),
              kvStoreProvider.overrideWithValue(MemoryKvStore()),
              capturePlatformProvider.overrideWithValue(_Inbox()),
              shakeSourceProvider.overrideWithValue(
                () => const Stream<Accel>.empty(),
              ),
              sessionProvider.overrideWith(
                (ref) => SessionController(
                  onboarded: true,
                  signedIn: true,
                  connected: true,
                ),
              ),
            ],
            child: const PulseApp(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 3));

      Future<void> shot(String name) async {
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 1);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          final f = File('$_dir/$name-$mode.png');
          await f.create(recursive: true);
          await f.writeAsBytes(data!.buffer.asUint8List());
        });
      }

      void go(String route) =>
          GoRouter.of(tester.element(find.byType(Scaffold).first)).go(route);

      BuildContext ctx() => tester.element(find.byType(Scaffold).first);

      Navigator.of(ctx()).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            body: SafeArea(
              child: Padding(
                padding: EdgeInsets.only(top: 40),
                child: BestMovesStrip(),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await shot('1-best-moves');
      Navigator.of(ctx()).pop();

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(seconds: 1));
      unawaited(showAllCombos(ctx()));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      await shot('2-all-combos');
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.byType(ComboRow).first);
      await tester.pump(const Duration(seconds: 1));
      await shot('3-combo-detail');

      Navigator.of(ctx()).pop();
      await tester.pump(const Duration(seconds: 1));
      Navigator.of(ctx()).pop();
      await tester.pump(const Duration(seconds: 1));
      go(Routes.splits);
      await tester.pump(const Duration(seconds: 1));
      await shot('4-splits');
      await tester.tap(find.text('Marina flat'));
      await tester.pump(const Duration(seconds: 1));
      await shot('5-group');
    }, skip: _dir == null);
  }
}

void unawaited(Future<Object?> f) {}
