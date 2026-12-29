import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/deposits.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/confirm_dialog.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/wealth_models.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/deposit_screens.dart';

// Dubai 22 Dec 2026, 10:00.
DateTime _now() => DateTime.utc(2026, 12, 22, 6);
const _today = CalDate(2026, 12, 22);

class _Rig {
  final store = MemoryHoldingStore();
  final reminders = RecordingReminders();
  late final svc = DepositService(
    store: store,
    reminders: reminders,
    clock: _now,
  );

  Future<List<ManualHolding>> fds() => store.holdings(kind: 'fd');
}

DepositMeta _fd({
  CalDate start = const CalDate(2026, 6, 22),
  CalDate end = const CalDate(2027, 6, 22),
  int rateBps = 500,
}) => DepositMeta(
  bank: 'Test Bank',
  principalMinor: 5000000,
  rateBps: rateBps,
  startOn: start,
  maturesOn: end,
);

Future<void> _pump(
  WidgetTester tester,
  _Rig rig, {
  bool dark = false,
  double textScale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        depositServiceProvider.overrideWithValue(rig.svc),
        documentsProvider.overrideWith(
          (ref) async => [
            WealthDocument(
              id: 'doc1',
              title: 'Sample FD certificate',
              category: DocCategory.fdCertificate,
              createdAt: DateTime(2026),
            ),
          ],
        ),
      ],
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: ListView(children: const [DepositSection()])),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _openRow(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(Key('fd_row_$id')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('add: empty state, fill the short form, save', (tester) async {
    final rig = _Rig();
    await _pump(tester, rig);
    expect(find.textContaining('Add an FD'), findsOneWidget);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fd_save')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('fd_bank')), 'Test Bank');
    await tester.enterText(find.byKey(const Key('fd_principal')), '100000');
    await tester.enterText(find.byKey(const Key('fd_rate')), '7');
    await tester.pumpAndSettle();
    // 12 months by default, quarterly, from today.
    expect(find.byKey(const Key('fd_preview')), findsOneWidget);
    expect(find.textContaining('22 Dec 2027'), findsOneWidget);

    await _tapKey(tester, 'fd_save');

    final saved = (await rig.fds()).single;
    final m = saved.deposit!;
    expect(m.bank, 'Test Bank');
    expect(m.principalMinor, 10000000);
    expect(m.rateBps, 700);
    expect(m.startOn, _today);
    expect(m.maturesOn, const CalDate(2027, 12, 22));
    expect(m.compounding, Compounding.quarterly);
    expect(saved.currency, 'AED');
    expect(saved.valueMinor, 10000000); // nothing earned on day one
    expect(rig.reminders.scheduled.length, 2);
    expect(find.byKey(Key('fd_row_${saved.id}')), findsOneWidget);
  });

  testWidgets('add as INR with monthly interest under More details', (
    tester,
  ) async {
    final rig = _Rig();
    await _pump(tester, rig);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('fd_bank')), 'Test Bank');
    await tester.enterText(find.byKey(const Key('fd_principal')), '500000');
    await tester.enterText(find.byKey(const Key('fd_rate')), '7.1');
    await tester.enterText(find.byKey(const Key('fd_months')), '24');
    await _tapText(tester, 'More details');
    await _tapText(tester, 'INR');
    await _tapText(tester, 'Monthly');
    await _tapText(tester, 'Sample FD certificate');
    await _tapKey(tester, 'fd_save');

    final saved = (await rig.fds()).single;
    expect(saved.currency, 'INR');
    expect(saved.deposit!.compounding, Compounding.monthly);
    expect(saved.deposit!.rateBps, 710);
    expect(saved.deposit!.documentId, 'doc1');
    expect(saved.deposit!.maturesOn, const CalDate(2028, 12, 22));
  });

  testWidgets('detail shows values; edit changes the rate and reminders', (
    tester,
  ) async {
    final rig = _Rig();
    final h = await rig.svc.save(meta: _fd(), currency: 'INR');
    await _pump(tester, rig);
    await _openRow(tester, h.id);

    expect(find.text('Value today'), findsOneWidget);
    expect(find.text('At maturity'), findsOneWidget);
    expect(find.text('Interest so far'), findsOneWidget);
    expect(find.text('Interest earned this financial year'), findsOneWidget);
    expect(find.text('Apr 2026 to Mar 2027'), findsOneWidget);
    expect(find.text('In 182 days'), findsOneWidget);

    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit fixed deposit'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('fd_rate')), '6');
    await tester.enterText(find.byKey(const Key('fd_months')), '18');
    await tester.pumpAndSettle();
    await _tapKey(tester, 'fd_save');

    final saved = (await rig.fds()).single;
    expect(saved.id, h.id);
    expect(saved.deposit!.rateBps, 600);
    expect(saved.deposit!.maturesOn, const CalDate(2027, 12, 22));
    expect(saved.valueMinor, depositValueMinor(saved.deposit!, _today));
    expect(
      rig.reminders.scheduled[depositNotificationId(h.id, 7)]!.$3,
      DateTime(2027, 12, 15, 9),
    );
    expect(find.text('6% a year'), findsOneWidget);
  });

  testWidgets('matured: Renewed rolls it over from the old maturity', (
    tester,
  ) async {
    final rig = _Rig();
    final old = _fd(
      start: const CalDate(2025, 12, 1),
      end: const CalDate(2026, 12, 1),
    );
    final h = await rig.svc.save(meta: old, currency: 'AED');
    await _pump(tester, rig);
    expect(find.text('Matured. Renewed or paid out?'), findsOneWidget);
    await _openRow(tester, h.id);
    expect(find.text('Renewed or paid out?'), findsOneWidget);

    await _tapKey(tester, 'fd_renewed');

    final m = (await rig.fds()).single.deposit!;
    expect(m.startOn, const CalDate(2026, 12, 1));
    expect(m.maturesOn, const CalDate(2027, 12, 1));
    expect(m.principalMinor, depositMaturityValueMinor(old));
    expect(find.text('Renewed or paid out?'), findsNothing);
    expect(rig.reminders.scheduled.length, 2);
  });

  testWidgets('matured: Paid out removes it after confirming', (tester) async {
    final rig = _Rig();
    final h = await rig.svc.save(
      meta: _fd(
        start: const CalDate(2025, 12, 1),
        end: const CalDate(2026, 12, 1),
      ),
      currency: 'AED',
    );
    await rig.svc.save(meta: _fd(), currency: 'AED');
    await _pump(tester, rig);
    await _openRow(tester, h.id);

    await _tapKey(tester, 'fd_paid_out');
    expect(find.byType(ConfirmDialog), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(ConfirmDialog),
        matching: find.text('Paid out'),
      ),
    );
    await tester.pumpAndSettle();

    final left = await rig.fds();
    expect(left, hasLength(1));
    expect(left.single.id, isNot(h.id));
    expect(
      rig.reminders.scheduled.keys.where(
        (k) =>
            k == depositNotificationId(h.id, 7) ||
            k == depositNotificationId(h.id, 1),
      ),
      isEmpty,
    );
    // Back on the list.
    expect(find.text('Fixed deposits'), findsOneWidget);
    expect(find.byKey(Key('fd_row_${h.id}')), findsNothing);
  });

  testWidgets('delete from the detail cancels its reminders', (tester) async {
    final rig = _Rig();
    final h = await rig.svc.save(meta: _fd(), currency: 'AED');
    await _pump(tester, rig);
    await _openRow(tester, h.id);
    await _tapKey(tester, 'fd_delete');
    await tester.tap(
      find.descendant(
        of: find.byType(ConfirmDialog),
        matching: find.text('Delete'),
      ),
    );
    await tester.pumpAndSettle();
    expect(await rig.fds(), isEmpty);
    expect(rig.reminders.scheduled, isEmpty);
  });

  for (final dark in [false, true]) {
    testWidgets('no overflow at 2x text (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      final rig = _Rig();
      final h = await rig.svc.save(meta: _fd(), currency: 'INR');
      await rig.svc.save(
        meta: _fd(
          start: const CalDate(2025, 12, 1),
          end: const CalDate(2026, 12, 1),
        ),
        currency: 'AED',
      );
      await _pump(tester, rig, dark: dark, textScale: 2);
      expect(tester.takeException(), isNull);
      await _openRow(tester, h.id);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      await _tapText(tester, 'More details');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
