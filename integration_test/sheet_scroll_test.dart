import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/router/router.dart' show rootNavigatorKey;
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/welcome_offers_providers.dart';
import 'package:pulse/features/cards/quick_pick_sheet.dart';
import 'package:pulse/features/cards/welcome_offers_section.dart';
import 'package:pulse/features/discover/all_features_sheet.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';
import 'package:pulse/main.dart' as app;

/// The real app on an iPhone SE simulator (the smallest screen we support):
/// opens real sheets, types into them with the real iOS keyboard up, scrolls
/// each to its end with finger drags, and checks the last line is on screen,
/// above the keyboard. .github/workflows/ios-sheet-proof.yml runs it while
/// recording the simulator screen.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every kind of sheet scrolls to its end on an iPhone SE', (
    tester,
  ) async {
    final errors = <String>[];
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      errors.add(d.summary.toString());
      prev?.call(d);
    };
    app.main();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(seconds: 1));
      if (i >= 7 && rootNavigatorKey.currentContext != null) break;
    }
    await _pause(tester, 1500);
    // A new install opens on the welcome page first: go on into the demo.
    final welcome = find.byKey(const Key('welcome_demo'));
    if (welcome.evaluate().isNotEmpty) {
      await tester.tap(welcome);
      await _pause(tester, 1500);
    }
    final root = rootNavigatorKey.currentContext!;
    final c = ProviderScope.containerOf(root);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    _log('screen ${screen.width.round()} x ${screen.height.round()} pt');

    // 1. Search: a long list with a search field at the top.
    showAllFeaturesSheet(root);
    await _pause(tester, 1200);
    await _type(
      tester,
      find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(EditableText),
          )
          .first,
      'a',
    );
    await _reachEnd(tester, 'Search, keyboard up');
    await _close(tester);
    await _reachEndAfterOpen(
      tester,
      () => showAllFeaturesSheet(root),
      'Search, keyboard down',
    );

    // 2. A payment's details: notes field near the bottom, delete at the end.
    final txs = await tester.runAsync(
      () => c.read(transactionsProvider.future),
    );
    if (txs != null && txs.isNotEmpty) {
      showPulseSheet<void>(root, builder: (_) => TxDetailSheet(tx: txs.first));
      await _pause(tester, 1200);
      await _reachEnd(tester, 'Payment details');
      final note = find.byKey(const Key('tx_note'));
      if (note.evaluate().isNotEmpty) {
        await _type(
          tester,
          find.descendant(of: note, matching: find.byType(EditableText)).first,
          'Lunch with the team',
        );
        await _reachEnd(tester, 'Payment details, typing a note');
      }
      await _close(tester);
    }

    // 3. Log a payment by hand: the form with the most fields.
    showPulseSheet<void>(root, builder: (_) => const AddManualTxSheet());
    await _pause(tester, 1200);
    final fields = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(EditableText),
    );
    await _type(tester, fields.first, '42');
    await _reachEnd(tester, 'Log a payment, amount');
    await _type(tester, fields.last, 'Taxi home from the airport');
    await _reachEnd(tester, 'Log a payment, last field');
    await _close(tester);

    // 4. Pick your cards: search at the top, a long list, Add at the bottom.
    showQuickPickCards(root);
    await _pause(tester, 1200);
    await _type(
      tester,
      find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(EditableText),
          )
          .first,
      'card',
    );
    await _reachEnd(tester, 'Pick your cards, searching');
    await _close(tester);

    // 5. A welcome offer: long text, no fields.
    final offers = await tester.runAsync(
      () => c.read(welcomeOffersProvider.future),
    );
    if (offers != null && offers.isNotEmpty) {
      await _reachEndAfterOpen(
        tester,
        () => showPulseSheet<void>(
          root,
          builder: (_) => OfferSheet(offers.first.card.id),
        ),
        'Welcome offer',
      );
    }

    FlutterError.onError = prev;
    expect(_problems, isEmpty, reason: _problems.join('\n'));
    expect(
      errors.where((e) => e.contains('overflow')).toList(),
      isEmpty,
      reason: errors.join('\n'),
    );
  });
}

final _problems = <String>[];

// ignore: avoid_print
void _log(String s) => print('SHEET-PROOF: $s');

Future<void> _pause(WidgetTester tester, int ms) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await tester.ensureVisible(field);
  await _pause(tester, 300);
  await tester.tap(field, warnIfMissed: false);
  await _pause(tester, 1200); // the iOS keyboard slides up
  await tester.enterText(field, text);
  await _pause(tester, 600);
  final kb = MediaQuery.viewInsetsOf(
    tester.element(find.byType(Navigator).first),
  ).bottom;
  _log('typing "$text": keyboard ${kb.round()} pt');
  final screenH =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final r = tester.getRect(field);
  if (r.bottom > screenH - kb + 0.5) {
    _problems.add('field "$text" is under the keyboard ($r, keyboard $kb)');
  }
}

Future<void> _reachEndAfterOpen(
  WidgetTester tester,
  void Function() open,
  String name,
) async {
  open();
  await _pause(tester, 1200);
  await _reachEnd(tester, name);
  await _close(tester);
}

/// Scrolls the open sheet to its end with finger drags, then checks its last
/// line is on screen and above the keyboard.
Future<void> _reachEnd(WidgetTester tester, String name) async {
  final sheet = find.byType(BottomSheet).last;
  for (var i = 0; i < 30; i++) {
    final scrollables = tester
        .stateList<ScrollableState>(
          find.descendant(of: sheet, matching: find.byType(Scrollable)),
        )
        .where((s) => s.position.axis == Axis.vertical)
        .toList();
    final open = scrollables
        .where((s) => s.position.pixels < s.position.maxScrollExtent - 1)
        .toList();
    if (open.isEmpty) break;
    final target = find.byWidget(open.last.widget);
    final r = tester.getRect(target);
    // A finger drag from the lower part of the visible list upwards.
    final kb = MediaQuery.viewInsetsOf(tester.element(sheet)).bottom;
    final screenH =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final bottom = [r.bottom, screenH - kb].reduce((a, b) => a < b ? a : b);
    // Start at the sheet's side edge, off any text field: on iOS a drag that
    // starts on a focused field's caret moves the caret instead of scrolling.
    // Near the sheet's side edge, where a thumb often lands.
    final from = Offset(tester.getRect(sheet).left + 6, bottom - 30);
    if (from.dy - r.top < 80) break;
    await tester.timedDragFrom(
      from,
      Offset(0, -(from.dy - r.top - 40).clamp(40, 260).toDouble()),
      const Duration(milliseconds: 450),
    );
    await _pause(tester, 350);
  }
  await _pause(tester, 900);

  final kb = MediaQuery.viewInsetsOf(
    tester.element(find.byType(Navigator).first),
  ).bottom;
  final screenH =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final limit = screenH - kb;
  var lowest = -1.0;
  var lowestText = '';
  for (final e
      in find
          .descendant(of: sheet, matching: find.byType(RichText))
          .evaluate()) {
    final ro = e.renderObject;
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
    final r = ro.localToGlobal(Offset.zero) & ro.size;
    if (r.height > 0 && r.bottom > lowest) {
      lowest = r.bottom;
      lowestText = (e.widget as RichText).text.toPlainText();
    }
  }
  final ok = lowest <= limit + 0.5;
  _log(
    '$name: last line "${lowestText.replaceAll('\n', ' ')}" ends at '
    '${lowest.round()} pt, visible down to ${limit.round()} pt '
    '(keyboard ${kb.round()}) -> ${ok ? 'REACHED' : 'CUT OFF'}',
  );
  if (!ok) _problems.add('$name: last line "$lowestText" is cut off');
}

Future<void> _close(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await _pause(tester, 700);
  rootNavigatorKey.currentState?.maybePop();
  await _pause(tester, 800);
}
