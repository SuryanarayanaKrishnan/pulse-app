// Tablets and wide windows: the app stays a centred phone-width column
// instead of stretching rows and card art edge to edge.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/phone_width.dart';

import '../qa/harness.dart';

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 11, 20, 10));
  tearDown(() => AppClock.source = DateTime.now);

  for (final route in ['/home', '/cards', '/budget', '/settings']) {
    testWidgets('$route is a centred column on an iPad', (tester) async {
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: route,
        size: const Size(1024, 1366),
        dpr: 1,
      );
      await app.settle(8);
      final page = tester.getRect(find.byType(Scaffold).first);
      expect(page.width, PhoneWidth.maxWidth);
      expect(page.left, (1024 - PhoneWidth.maxWidth) / 2);
      await shutDown(tester);
    });
  }

  testWidgets('a phone keeps its full width', (tester) async {
    final app = await launchApp(tester, data: QaData.demo, location: '/home');
    await app.settle(8);
    expect(tester.getRect(find.byType(Scaffold).first).width, 390);
    await shutDown(tester);
  });
}
