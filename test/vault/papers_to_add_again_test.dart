import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/vault/release.dart';
import 'package:pulse/core/vault/vault_models.dart';
import 'package:pulse/data/local/files_to_add_again.dart';
import 'package:pulse/data/local/vault_store.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/vault/vault_screen.dart';

final t0 = DateTime.utc(2026, 11, 1);

VaultEntry ent(String id, String inst, {String title = ''}) => VaultEntry(
  id: id,
  type: VaultType.identity,
  institution: inst,
  title: title,
  createdAt: t0,
  updatedAt: t0,
);

Future<void> pump(
  WidgetTester tester,
  MemoryVaultStore store, {
  double textScale = 1,
  bool dark = false,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        vaultStoreProvider.overrideWithValue(store),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        inactivityRelayProvider.overrideWithValue(
          const UnavailableInactivityRelay(),
        ),
      ],
      child: MaterialApp(
        theme: dark ? PulseTheme.dark : PulseTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const VaultScreen(),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

MemoryVaultStore withNote(List<String> ids) {
  final store = MemoryVaultStore(
    entries: [
      ent('v1', 'Sample Bank', title: 'Passport copy'),
      ent('v2', 'Sample Insurer'),
      ent('v3', 'Untouched Co'),
    ],
  );
  store.settings[filesToAddAgainSetting] = encodeFilesToAddAgain([
    for (final id in ids) FileToAddAgain(table: 'vault_entries', id: id),
    // A row of another table is not the vault's to show.
    const FileToAddAgain(table: 'document_attachments', id: 'd1'),
  ]);
  return store;
}

void main() {
  testWidgets('no note, no card', (tester) async {
    await pump(tester, MemoryVaultStore(entries: [ent('v1', 'Sample Bank')]));
    expect(find.byKey(const Key('vault_papers_to_add_again')), findsNothing);
  });

  testWidgets('lists the entries to add papers to, and Dismiss hides it', (
    tester,
  ) async {
    final store = withNote(['v1', 'v2']);
    await pump(tester, store);
    final card = find.byKey(const Key('vault_papers_to_add_again'));
    expect(card, findsOneWidget);
    expect(find.text('Add papers again'), findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.text('Sample Bank, Passport copy'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Sample Insurer')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Untouched Co')),
      findsNothing,
    );
    expect(
      tester.getSize(find.byKey(const Key('vault_add_again_v1'))).height,
      greaterThanOrEqualTo(48),
    );

    await tester.tap(find.byKey(const Key('vault_add_again_dismiss')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(card, findsNothing);
    expect(decodeFilesToAddAgain(store.settings[filesToAddAgainSetting]), [
      const FileToAddAgain(table: 'document_attachments', id: 'd1'),
    ]);
  });

  testWidgets('tapping an entry opens it to add the paper', (tester) async {
    await pump(tester, withNote(['v2']));
    expect(find.text('Add 1 paper again'), findsOneWidget);
    await tester.tap(find.byKey(const Key('vault_add_again_v2')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('vault_institution')), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('fits at text scale 2 (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      await pump(tester, withNote(['v1', 'v2']), textScale: 2, dark: dark);
      expect(
        find.byKey(const Key('vault_papers_to_add_again')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      final semantics = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.byKey(const Key('vault_add_again_dismiss'))),
        matchesSemantics(
          label: 'Dismiss',
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
          hasFocusAction: true,
        ),
      );
      semantics.dispose();
    });
  }
}
