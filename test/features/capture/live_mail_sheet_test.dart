import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/shortcut_links.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/features/capture/live_mail_sheet.dart';

/// #754, #755: the setup sheet for "a new email starts a check".
Future<List<Uri>> _pump(
  WidgetTester tester, {
  required LiveMailWay way,
  MailAlertStatus status = (last: null, delaySeconds: null),
  double scale = 1,
}) async {
  tester.view
    ..physicalSize = const Size(393 * 3, 852 * 3)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final opened = <Uri>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        liveMailWayProvider.overrideWithValue(way),
        mailAlertStatusProvider.overrideWith((ref) async => status),
        urlOpenerProvider.overrideWithValue((u) async {
          opened.add(u);
          return true;
        }),
      ],
      child: MaterialApp(
        theme: PulseTheme.light,
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: w!,
        ),
        home: const Scaffold(body: LiveMailSheet()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

void main() {
  test('the way follows the phone', () {
    LiveMailWay way(int? ios) {
      final c = ProviderContainer(
        overrides: [iosMajorVersionProvider.overrideWithValue(ios)],
      );
      addTearDown(c.dispose);
      return c.read(liveMailWayProvider);
    }

    expect(way(27), LiveMailWay.iosAlert);
    expect(way(28), LiveMailWay.iosAlert);
    expect(way(26), LiveMailWay.iosMail);
  });

  testWidgets('iOS 27: Notification automation on the Gmail app', (
    tester,
  ) async {
    final opened = await _pump(tester, way: LiveMailWay.iosAlert);
    expect(find.textContaining('pick Notification'), findsOneWidget);
    expect(find.textContaining('"Check for new mail"'), findsOneWidget);
    expect(find.textContaining('Not used yet.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('live_mail_open')));
    expect(opened, [ShortcutDeepLinks.createAutomation]);
  });

  testWidgets('older iOS says that Apple Mail can take a while', (
    tester,
  ) async {
    await _pump(tester, way: LiveMailWay.iosMail);
    expect(find.textContaining('this way can take a while'), findsOneWidget);
    expect(find.textContaining('pick Notification'), findsNothing);
  });

  testWidgets('fits at twice the text size', (tester) async {
    await _pump(tester, way: LiveMailWay.iosAlert, scale: 2);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('live_mail_open')), findsOneWidget);
  });

  test('the status says how long the last email took', () {
    final now = DateTime.utc(2026, 12, 29, 12);
    String s(int? d, {int ago = 5}) => liveMailStatus((
      last: now.subtract(Duration(minutes: ago)),
      delaySeconds: d,
    ), now: now);
    expect(s(14), contains('14 seconds after it arrived'));
    expect(s(1), contains('1 second after'));
    expect(s(900), contains('15 minutes after'));
    expect(s(null), 'Working. Last check 5 minutes ago.');
    expect(s(null, ago: 0), 'Working. Last check just now.');
  });
}
