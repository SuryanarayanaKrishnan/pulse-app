import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/fee_providers.dart';
import 'package:pulse/data/local/card_value_report.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/core/engine/fee_tracker.dart';
import 'package:pulse/features/cards/card_value_widgets.dart';

CardValueReport _report({
  String? sourceUrl = 'https://www.sib.ae/fees',
  String? verifiedOn = '2026-11-24',
  int? spend = 1000000,
  List<FeeEvidence> evidence = const [],
  CalDate? firstSeen,
}) => CardValueReport(
  extras: {
    'a': CardExtras(
      accountId: 'a',
      title: 'SIB Cashback',
      estimated: false,
      feeRule: FeeRule(
        feeMinor: 19900,
        spendMinor: spend,
        text: 'AED 10,000 retail spend in the card cycle waives the fee',
        confirmed: verifiedOn != null,
        verifiedOn: verifiedOn,
        sourceUrl: sourceUrl,
        quote: verifiedOn == null
            ? null
            : 'AED 10,000 in retail spend during the card cycle',
      ),
      feeSpends: const [FeeSpendItem(CalDate(2026, 10, 1), 400000)],
      feeEvidence: evidence,
      firstSeen: firstSeen,
    ),
  },
);

Widget _app(Widget home, List<Override> overrides) {
  PulseTheme.useGoogleFonts = false;
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: PulseTheme.light,
      home: Scaffold(body: SingleChildScrollView(child: home)),
    ),
  );
}

void main() {
  late MemoryKvStore kv;
  late RecordingReminders reminders;
  setUp(() {
    AppClock.source = () => DateTime.utc(2026, 11, 29, 8);
    kv = MemoryKvStore();
    reminders = RecordingReminders();
  });
  tearDown(() => AppClock.source = DateTime.now);

  List<Override> overrides(CardValueReport r) => [
    cardValueProvider.overrideWith((ref) async => r),
    kvStoreProvider.overrideWithValue(kv),
    remindersProvider.overrideWithValue(reminders),
  ];

  testWidgets('without a fee date: fee, prompt, rule and source', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const CardValueSection('a'), overrides(_report())),
    );
    await tester.pumpAndSettle();
    expect(find.text('AED 199 a year'), findsOneWidget);
    expect(find.textContaining('Tell us when it posts'), findsOneWidget);
    expect(find.textContaining('waives the fee'), findsOneWidget);
    expect(
      find.textContaining(
        '“AED 10,000 in retail spend during the card cycle” · sib.ae · checked 2026-11-24',
      ),
      findsOneWidget,
    );
    expect(find.text('Fee waiver'), findsOneWidget);
    expect(find.textContaining('AED 6,000 to go'), findsOneWidget);
  });

  testWidgets('with a fee date: countdown and the ask-the-bank action', (
    tester,
  ) async {
    kv.data[feePrefsKey] = '{"dates":{"a":"2026-12-10"},"sent":[]}';
    await tester.pumpWidget(
      _app(const CardValueSection('a'), overrides(_report())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Posts 10 Dec · in 11 days'), findsOneWidget);
    expect(find.byKey(const Key('fee_action_row')), findsOneWidget);
    expect(find.textContaining('close the card before 10 Dec'), findsOneWidget);
  });

  testWidgets('unconfirmed rules say so', (tester) async {
    await tester.pumpWidget(
      _app(
        const CardValueSection('a'),
        overrides(_report(verifiedOn: null, sourceUrl: null)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Not confirmed with the bank'), findsOneWidget);
  });

  testWidgets('strip and notification: sent once per stage', (tester) async {
    kv.data[feePrefsKey] = '{"dates":{"a":"2026-12-20"},"sent":[]}';
    await tester.pumpWidget(_app(const FeeWatchStrip(), overrides(_report())));
    await tester.pumpAndSettle();
    expect(find.text('Fees coming up'), findsOneWidget);
    expect(find.text('SIB Cashback'), findsOneWidget);
    expect(reminders.scheduled, hasLength(1));
    final (title, body, _) = reminders.scheduled.values.single;
    expect(title, 'SIB Cashback fee in 21 days');
    expect(body, contains('AED 6,000 more spend by 20 Dec'));
    expect(kv.data[feePrefsKey], contains('fee.a.2026-12-20.30'));

    // Opening again does not send a second notification.
    reminders.scheduled.clear();
    await tester.pumpWidget(_app(const FeeWatchStrip(), overrides(_report())));
    await tester.pumpAndSettle();
    expect(reminders.scheduled, isEmpty);
  });

  testWidgets('strip is hidden when the fee is far off or waived', (
    tester,
  ) async {
    kv.data[feePrefsKey] = '{"dates":{"a":"2027-06-01"},"sent":[]}';
    await tester.pumpWidget(_app(const FeeWatchStrip(), overrides(_report())));
    await tester.pumpAndSettle();
    expect(find.text('Fees coming up'), findsNothing);
    expect(reminders.scheduled, isEmpty);
  });

  testWidgets('suggests the date from a past fee charge; confirm saves it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const CardValueSection('a'),
        overrides(
          _report(
            evidence: const [
              FeeEvidence(CalDate(2026, 3, 12), 19900, 'ANNUAL CARD FEE'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Looks like the fee posted on 12 Mar 2026'),
      findsOneWidget,
    );
    expect(kv.data[feePrefsKey], isNull); // nothing saved yet
    await tester.tap(find.byKey(const Key('fee_guess_confirm')));
    await tester.pumpAndSettle();
    expect(kv.data[feePrefsKey], contains('"a":"2026-03-12"'));
    expect(find.byKey(const Key('fee_guess_row')), findsNothing);
    expect(find.text('Posts 12 Mar · in 103 days'), findsOneWidget);
  });

  testWidgets('first-transaction guess is labelled rough', (tester) async {
    await tester.pumpWidget(
      _app(
        const CardValueSection('a'),
        overrides(_report(firstSeen: const CalDate(2025, 6, 9))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Rough guess: around 9 Jun'), findsOneWidget);
  });
}
