// One confirm dialog everywhere: safe choice plain, risky choice red, and at
// the largest text on the smallest phone it scrolls instead of overflowing.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/confirm_dialog.dart';

const _long =
    'Every stored version is permanently deleted and backup is turned off. '
    'Your data on this phone is not touched. This cannot be undone.';

Future<Future<bool?> Function()> _open(
  WidgetTester tester, {
  double scale = 1,
  Size size = const Size(393, 852),
  bool destructive = true,
}) async {
  late BuildContext ctx;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: PulseTheme.light,
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );
  return () => confirmAction(
    ctx,
    title: 'Delete your cloud backup?',
    message: _long,
    confirm: 'Delete',
    confirmKey: const Key('yes'),
    cancelKey: const Key('no'),
    destructive: destructive,
  );
}

Color _ink(WidgetTester tester, String key) => tester
    .widget<TextButton>(find.byKey(Key(key)))
    .style!
    .foregroundColor!
    .resolve({})!;

void main() {
  testWidgets('confirm says true, cancel says false', (tester) async {
    final open = await _open(tester);
    var result = open();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('yes')));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    result = open();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('no')));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
  });

  testWidgets('risky choice is red, safe choice is plain text', (tester) async {
    final open = await _open(tester);
    open();
    await tester.pumpAndSettle();
    expect(_ink(tester, 'yes'), PulseColors.light.negative);
    expect(_ink(tester, 'no'), PulseColors.light.textPrimary);
  });

  testWidgets('a mild change uses the accent, not red', (tester) async {
    final open = await _open(tester, destructive: false);
    open();
    await tester.pumpAndSettle();
    expect(_ink(tester, 'yes'), PulseColors.light.accent);
  });

  testWidgets('largest text on iPhone SE scrolls, nothing overflows', (
    tester,
  ) async {
    final open = await _open(tester, scale: 3.1, size: const Size(320, 568));
    open();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('yes')),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.getRect(find.byKey(const Key('yes'))).bottom, lessThan(568));
  });
}
