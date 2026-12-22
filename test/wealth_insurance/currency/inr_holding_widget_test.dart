import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/screen_header.dart' show RoundIconButton;
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/wallet/add_sheets.dart';
import 'package:pulse/features/wallet/holding_currency.dart';

/// AED per rupee in this test (synthetic).
const _inrAed = 0.044;

/// Holdings kept in memory; INR ones are converted like the local
/// repository does: the original amount kept, the AED "about".
class _Holdings extends MockPulseRepository {
  _Holdings(List<Asset> start)
    : _assets = [...start],
      super(latency: Duration.zero);
  final List<Asset> _assets;
  final added = <String>[];
  final updated = <String>[];

  Asset _make(String id, String name, AssetKind kind, double v, String cur) {
    if (cur == 'AED') {
      return Asset(id: id, name: name, kind: kind, value: v, editable: true);
    }
    final held = (v * 100).round();
    return Asset(
      id: id,
      name: name,
      kind: kind,
      value: (held * _inrAed).round() / 100,
      editable: true,
      originalMinor: held,
      originalCurrency: cur,
      fxApprox: true,
    );
  }

  @override
  Future<List<Asset>> assets() async => List.of(_assets);

  @override
  Future<Asset> addAsset({
    required String name,
    required AssetKind kind,
    required double value,
    String currency = 'AED',
  }) async {
    added.add('$name ${kind.name} $value $currency');
    final a = _make('n${_assets.length}', name, kind, value, currency);
    _assets.add(a);
    return a;
  }

  @override
  Future<void> updateAsset(
    String id, {
    required String name,
    required double value,
    String currency = 'AED',
  }) async {
    updated.add('$id $name $value $currency');
    final i = _assets.indexWhere((a) => a.id == id);
    _assets[i] = _make(id, name, _assets[i].kind, value, currency);
  }
}

const _flat = Asset(
  id: 'm1',
  name: 'Marina flat',
  kind: AssetKind.realEstate,
  value: 1000000,
  editable: true,
);

const _noRate = Asset(
  id: 'x1',
  name: 'Odd plot',
  kind: AssetKind.realEstate,
  value: 0,
  note: 'No XYZ rate yet',
  editable: true,
  originalMinor: 500000,
  originalCurrency: 'XYZ',
  fxApprox: true,
);

Future<MemoryKvStore> _open(WidgetTester tester, _Holdings repo) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final kv = MemoryKvStore();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        kvStoreProvider.overrideWithValue(kv),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: const PulseApp(initialLocation: '/wealth'),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 3));
  return kv;
}

Future<void> _openAddSheet(WidgetTester tester) async {
  await tester.tap(
    find.ancestor(
      of: find.byIcon(Icons.add_rounded),
      matching: find.byType(RoundIconButton),
    ),
  );
  await tester.pumpAndSettle();
  final row = find.text('Other asset or loan');
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

Future<void> _drill(WidgetTester tester, String kind) async {
  final tile = find.byKey(Key('wealth-tile-$kind'));
  await tester.scrollUntilVisible(
    tile,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('add a holding in rupees: the row shows ₹ first, then AED', (
    tester,
  ) async {
    final repo = _Holdings(const [_flat]);
    final kv = await _open(tester, repo);

    await _openAddSheet(tester);
    expect(find.byType(HoldingCurrencyPrefix), findsOneWidget);
    await tester.tap(find.byKey(const Key('holding_currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('holding_currency_INR')).last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(
        TextField,
        'Name (optional), like "Marina apartment"',
      ),
      'Pune flat',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Value today'),
      '450000',
    );
    await tester.pump();
    // The preview reads in lakh grouping.
    expect(find.text('₹4,50,000'), findsOneWidget);

    await tester.ensureVisible(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(repo.added, ['Pune flat realEstate 450000.0 INR']);
    expect(kv.data[holdingCurrencyKey], 'INR');

    await _drill(tester, 'realEstate');
    expect(find.text('Pune flat'), findsOneWidget);
    expect(find.textContaining('₹4,50,000 · about AED 19,800'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the next holding starts in the currency used last', (
    tester,
  ) async {
    final repo = _Holdings(const [_flat]);
    final kv = await _open(tester, repo);
    kv.data[holdingCurrencyKey] = 'INR';

    await _openAddSheet(tester);
    expect(
      find.descendant(
        of: find.byType(HoldingCurrencyPrefix),
        matching: find.text('₹'),
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Value today'),
      '1000',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(repo.added.single, endsWith(' INR'));
  });

  testWidgets('editing a rupee holding edits the rupee amount', (tester) async {
    final repo = _Holdings(const [
      Asset(
        id: 'p1',
        name: 'Pune flat',
        kind: AssetKind.realEstate,
        value: 19800,
        editable: true,
        originalMinor: 45000000,
        originalCurrency: 'INR',
        fxApprox: true,
      ),
    ]);
    await _open(tester, repo);
    await _drill(tester, 'realEstate');
    await tester.tap(find.text('Pune flat'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.byKey(const Key('edit_asset_value')),
    );
    expect(field.controller!.text, '450000');
    await tester.enterText(find.byKey(const Key('edit_asset_value')), '500000');
    await tester.tap(find.byKey(const Key('edit_asset_save')));
    await tester.pumpAndSettle();
    expect(repo.updated, ['p1 Pune flat 500000.0 INR']);
    expect(find.textContaining('₹5,00,000 · about AED 22,000'), findsOneWidget);
  });

  testWidgets('a holding with no rate still says so', (tester) async {
    await _open(tester, _Holdings(const [_flat, _noRate]));
    await _drill(tester, 'realEstate');
    expect(find.textContaining('XYZ 5,000 · No XYZ rate yet'), findsOneWidget);
    expect(find.textContaining('about AED'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'the sheet with rupees fits at 2x text (${dark ? 'dark' : 'light'})',
      (tester) async {
        PulseTheme.useGoogleFonts = false;
        tester.view.physicalSize = const Size(1170, 2532);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final kv = MemoryKvStore()..data[holdingCurrencyKey] = 'INR';
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              repositoryProvider.overrideWithValue(_Holdings(const [])),
              analyticsProvider.overrideWithValue(NoopAnalytics()),
              kvStoreProvider.overrideWithValue(kv),
            ],
            child: MaterialApp(
              theme: dark ? PulseTheme.dark : PulseTheme.light,
              builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: const Scaffold(
                body: SingleChildScrollView(child: AddAssetSheet()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Value today'),
          '12500000',
        );
        await tester.pump();
        expect(find.text('₹1,25,00,000'), findsOneWidget);
        await tester.tap(find.byKey(const Key('holding_currency')));
        await tester.pumpAndSettle();
        expect(find.text('Indian rupee (₹)'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
