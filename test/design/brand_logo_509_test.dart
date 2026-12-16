import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/logos/merchant_domains.dart';
import 'package:pulse/core/logos/merchant_logos.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/models.dart';

/// #509: in a list of what is due, a Tesla subscription kept its initials
/// while Anthropic showed its logo. "TESLA" is matched only as the whole
/// name, so the names Tesla's charges actually carry ("TESLA INC", "Tesla
/// Premium Connectivity") found no logo. Synthetic names, a 2x2 test PNG and
/// a fake logo service only.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEElEQVR4nGP4z8AARAwQCgAf'
  '7gP9i18U1AAAAABJRU5ErkJggg==',
);

void main() {
  group('Tesla rows find the Tesla logo', () {
    for (final name in [
      'Tesla',
      'TESLA',
      'TESLA INC',
      'Tesla, Inc.',
      'TESLA MOTORS',
      'TESLA MOTORS DUBAI AE',
      'Tesla Premium Connectivity',
      'TESLA SUPERCHARGER',
      'Tesla Subscription',
    ]) {
      test(name, () {
        for (final c in [
          SpendCategory.other,
          SpendCategory.byId('transport')!,
        ]) {
          expect(merchantLogoDomain(name, c), 'tesla.com', reason: c.id);
        }
      });
    }
  });

  test('never a wrong logo: other businesses named Tesla keep initials', () {
    for (final name in [
      'TESLA AUTO REPAIR GARAGE',
      'NIKOLA TESLA CAFE',
      'TESLA CLINIC',
    ]) {
      expect(
        merchantLogoDomain(name, SpendCategory.other),
        isNull,
        reason: name,
      );
    }
  });

  test('Anthropic still resolves the same way', () {
    for (final name in ['Anthropic', 'Anthropic, PBC', 'CLAUDE.AI']) {
      expect(
        merchantLogoDomain(name, SpendCategory.other),
        'anthropic.com',
        reason: name,
      );
    }
  });

  testWidgets('a due-list row for Tesla shows a logo; an unknown shop keeps '
      'its initials', (tester) async {
    PulseTheme.useGoogleFonts = false;
    final asked = <String>[];
    final s = MerchantLogos(
      fetch: (d) async {
        asked.add(d);
        return _png;
      },
      cacheDir: () async => null,
    );
    MerchantLogos.debugAvailable = true;
    MerchantLogos.instance = s;
    addTearDown(() {
      MerchantLogos.debugAvailable = null;
      MerchantLogos.instance = MerchantLogos();
    });
    Widget mark(String name) =>
        MerchantMark(merchant: name, category: SpendCategory.other, size: 36);
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              KeyedSubtree(
                key: const Key('anthropic'),
                child: mark('Anthropic, PBC'),
              ),
              KeyedSubtree(key: const Key('tesla'), child: mark('TESLA INC')),
              KeyedSubtree(
                key: const Key('tesla_pc'),
                child: mark('Tesla Premium Connectivity'),
              ),
              KeyedSubtree(key: const Key('local'), child: mark('Streamly')),
            ],
          ),
        ),
      ),
    );
    await tester.runAsync(s.settle);
    await tester.pump();
    for (final k in ['anthropic', 'tesla', 'tesla_pc']) {
      expect(
        find.descendant(
          of: find.byKey(Key(k)),
          matching: find.byKey(const Key('merchant_logo')),
        ),
        findsOneWidget,
        reason: '$k shows its logo',
      );
    }
    expect(
      find.descendant(
        of: find.byKey(const Key('local')),
        matching: find.byKey(const Key('merchant_mark')),
      ),
      findsOneWidget,
      reason: 'an unknown shop keeps its initials',
    );
    expect(asked.toSet(), {'anthropic.com', 'tesla.com'});
  });
}
