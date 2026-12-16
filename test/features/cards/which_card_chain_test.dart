import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/local/tabby_instalments_store.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/tabby_instalments_section.dart'
    show instalmentPlansProvider;

import '../../qa/harness.dart';

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 12, 11, 10));
  tearDown(() => AppClock.source = DateTime.now);

  // #496: the line said SIB and the sheet it opened said Tabby. With a Tabby
  // card paid off by a SIB card, every line names the card the sheet names.
  testWidgets('each line names the same card its sheet opens with', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      size: const Size(1170, 5200),
    );
    final repo = app.container.read(repositoryProvider);
    await app.real(() async {
      await repo.addCard(
        catalogId: 'sib-cashback',
        last4: '1093',
        limit: 15000,
        owed: 1240,
      );
      await repo.addCard(
        catalogId: 'tabby-card',
        last4: '7710',
        limit: 5000,
        owed: 640,
      );
    });
    app.container.invalidate(repositoryProvider);
    await app.settle(10);

    // Failures here should report, not vanish into the harness log.
    app.errors.uninstall();
    final lines = find.descendant(
      of: find.byKey(const Key('which-card-answers')),
      matching: find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('which-card-answer-'),
      ),
    );
    final keys = [
      for (final w in tester.widgetList(lines))
        (w.key! as ValueKey<String>).value,
    ];
    expect(keys, isNotEmpty);
    var chained = false;
    for (final k in keys) {
      final line = find.byKey(Key(k));
      final said = [
        for (final t in tester.widgetList<Text>(
          find.descendant(of: line, matching: find.byType(Text)),
        ))
          t.data ?? '',
      ];
      await tester.ensureVisible(line);
      await tester.tap(line);
      await app.settle(6);
      final named = tester
          .widget<Text>(find.byKey(const Key('checkout_best_name')))
          .data!;
      expect(
        said.any(
          (s) =>
              s == named ||
              (s.contains(', paid with ') &&
                  named.startsWith(s.split(',').first)),
        ),
        isTrue,
        reason: '$k said $said, the sheet said $named',
      );
      if (find.byKey(const Key('checkout_chain')).evaluate().isNotEmpty) {
        chained = true;
        expect(said, contains('Tabby, paid with SIB'));
      }
      await app.go('/home');
      await app.settle(6);
    }
    expect(chained, isTrue, reason: 'Tabby repaid by SIB is an answer');
    await shutDown(tester);
  });

  // #495: a Tabby plan paid from the SIB card reads as Tabby's, paid with SIB.
  testWidgets('Tabby instalments name the card that pays them', (tester) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/cards',
      size: const Size(1170, 5200),
    );
    final repo = app.container.read(repositoryProvider);
    await app.real(() async {
      final sib = await repo.addCard(
        catalogId: 'sib-cashback',
        last4: '1093',
        limit: 15000,
        owed: 1240,
      );
      await addInstalmentPlan(
        app.db!,
        merchant: 'Namshi',
        totalMinor: 80000,
        first: const CalDate(2026, 12, 20),
        paidWithCardId: sib.id,
      );
    });
    app.container.invalidate(repositoryProvider);
    app.container.invalidate(instalmentPlansProvider);
    await app.settle(10);
    app.errors.uninstall();
    expect(find.text('Tabby instalments'), findsOneWidget);
    expect(find.textContaining('Paid with SIB'), findsNWidgets(4));
    await shutDown(tester);
  });
}
