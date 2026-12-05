// Renders the five tabs (tall, so more of each page shows) to PNG for the
// "needs no introduction" cleanup. Skipped unless SCREENS_DIR is set:
//
//   SCREENS_DIR=/mnt/project-files/audit/simplify/after flutter test test/screens/simplify_screens_test.dart
@TestOn('vm')
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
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
  final display = FontLoader('PulseDisplay')
    ..addFont(bytes('assets/fonts/Fraunces_500Medium.ttf'))
    ..addFont(bytes('assets/fonts/Fraunces_600SemiBold.ttf'));
  await display.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      bytes(
        '${Platform.environment['FLUTTER_ROOT'] ?? '/home/user/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
    );
  await icons.load();
}

void main() {
  for (final tab in ['Home', 'Budget', 'Cards', 'Splits', 'Wealth']) {
    testWidgets('simplify $tab', (tester) async {
      await tester.runAsync(_loadFonts);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/sensors/accelerometer'),
        (_) async => null,
      );
      PulseTheme.useGoogleFonts = false;
      PulseTheme.testFontFamily = 'PulseInter';
      addTearDown(() => PulseTheme.testFontFamily = null);
      tester.view.physicalSize = const Size(390 * 2, 1500 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final kv = MemoryKvStore();
      for (final t in TipTab.values) {
        kv.data['tips.seen.${t.key}'] = '1';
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
            ],
            child: const PulseApp(),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> shot(String name) async {
        await tester.pump(const Duration(milliseconds: 600));
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          final f = File('$_dir/${name.toLowerCase()}.png');
          await f.create(recursive: true);
          await f.writeAsBytes(data!.buffer.asUint8List());
        });
      }

      await settle();
      if (tab != 'Home') await tester.tap(find.text(tab).last);
      await settle();
      await shot(tab);
      if (tab == 'Wealth') {
        final cash = find.byKey(const Key('wealth-tile-cash'));
        if (cash.evaluate().isNotEmpty) {
          await tester.tap(cash);
          await settle();
          await shot('wealth-cash');
        }
      }
      if (tab == 'Budget') {
        final more = find.byKey(const Key('chart-chip-flow'));
        if (more.evaluate().isNotEmpty) {
          await tester.ensureVisible(more);
          await tester.tap(more);
          await settle();
          await shot('budget-charts');
        }
      }
    }, skip: _dir == null);
  }
}
