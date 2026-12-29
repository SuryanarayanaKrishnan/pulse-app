import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/valuation.dart' show DueStatus;
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/local/mail_suggestions.dart';
import 'package:pulse/data/wealth_service.dart';
import 'package:pulse/features/wealth/mail_wealth.dart';
import 'package:pulse/features/wealth/wealth_sections.dart';

/// Upcoming on Wealth shows the soonest 6 lines and 3 mail suggestions,
/// with "See all" to the rest (#619).
List<UpcomingItem> _items(int n) => [
  for (var i = 0; i < n; i++)
    UpcomingItem(
      kind: UpcomingKind.document,
      refId: 'doc$i',
      title: 'Sample document $i',
      detail: 'Renews soon',
      date: CalDate(2027, 1, 1).addDays(i),
      status: DueStatus.upcoming,
    ),
];

List<MailSuggestion> _mail(int n) => [
  for (var i = 0; i < n; i++)
    MailSuggestion(
      id: 'm$i',
      kind: MailSuggestionKind.policyRenewed,
      title: 'Sample renewal $i',
      detail: 'Renewal updated from a mail',
      date: const CalDate(2027, 2, 1),
      seenOn: const CalDate(2026, 12, 20),
    ),
];

Future<void> _pump(WidgetTester t, int items, int mail) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        wealthUpcomingProvider.overrideWith((_) async => _items(items)),
        mailSuggestionsProvider.overrideWith((_) async => _mail(mail)),
      ],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: const Scaffold(
          body: SingleChildScrollView(child: UpcomingSection()),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

int _count(String prefix) => find
    .byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith(prefix),
    )
    .evaluate()
    .length;

void main() {
  testWidgets('few items: all shown, no See all', (t) async {
    await _pump(t, 4, 2);
    expect(_count('upcoming-document-'), 4);
    expect(_count('mail-suggestion-policyRenewed-'), 2);
    expect(find.text('See all'), findsNothing);
  });

  testWidgets('many items: 6 lines, 3 suggestions, See all opens the rest', (
    t,
  ) async {
    await _pump(t, 20, 7);
    expect(_count('upcoming-document-'), upcomingShown);
    expect(_count('mail-suggestion-policyRenewed-'), mailSuggestionsShown);
    expect(find.text('See all'), findsOneWidget);
    await t.tap(find.text('See all'));
    await t.pumpAndSettle();
    expect(find.byType(UpcomingAllScreen), findsOneWidget);
    expect(find.text('20 coming up'), findsOneWidget);
    // Every suggestion shows in full.
    expect(_count('mail-suggestion-policyRenewed-'), 7);
    final last = find.byKey(const Key('upcoming_all-document-doc19-19'));
    await t.scrollUntilVisible(
      last,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(last, findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.byType(UpcomingAllScreen), findsNothing);
  });

  testWidgets('only suggestions over the cap still get See all', (t) async {
    await _pump(t, 0, 5);
    expect(_count('mail-suggestion-policyRenewed-'), mailSuggestionsShown);
    expect(find.text('See all'), findsOneWidget);
  });
}
