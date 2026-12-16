import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/logos/bank_brand.dart';
import 'package:pulse/core/logos/merchant_logos.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/bank_mark.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Synthetic issuers and a 2x2 test PNG only; no network.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEElEQVR4nGP4z8AARAwQCgAf'
  '7gP9i18U1AAAAABJRU5ErkJggg==',
);

void main() {
  late Directory dir;
  late List<String> asked;

  MerchantLogos store() => MerchantLogos(
    fetch: (domain) async {
      asked.add(domain);
      return _png;
    },
    cacheDir: () async => dir,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('bank_plate');
    asked = [];
    MerchantLogos.debugAvailable = true;
  });
  tearDown(() {
    MerchantLogos.debugAvailable = null;
    MerchantLogos.instance = MerchantLogos();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<void> pumpPlate(WidgetTester tester, String issuer) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(body: BankPlate(issuer: issuer, height: 28)),
      ),
    );
    await tester.pump();
  }

  testWidgets('plate is wide, wordmark typeset, never initials', (
    tester,
  ) async {
    MerchantLogos.instance = store();
    await pumpPlate(tester, 'Emirates NBD');
    final size = tester.getSize(find.byKey(const Key('bank_plate')));
    expect(size.height, 28);
    expect(size.width, greaterThan(size.height * 2));
    expect(find.text('Emirates NBD'), findsOneWidget);
    expect(find.text('EN'), findsNothing);
    expect(find.byKey(const Key('bank_plate_spine')), findsOneWidget);
  });

  testWidgets('unknown issuer still plates its own name', (tester) async {
    MerchantLogos.instance = store();
    await pumpPlate(tester, 'Example Bank');
    expect(find.text('Example Bank'), findsOneWidget);
    expect(asked, isEmpty);
  });

  testWidgets('monogram prefers short brand name: FAB, never FB', (
    tester,
  ) async {
    MerchantLogos.instance = store();
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: const Scaffold(
          body: Row(
            children: [
              BankMark(issuer: 'First Abu Dhabi Bank'),
              BankMark(issuer: 'ADCB'),
              BankMark(issuer: 'Emirates NBD'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('FAB'), findsOneWidget);
    expect(find.text('FB'), findsNothing);
    expect(find.text('ADCB'), findsOneWidget);
    // Long wordmark keeps initials on the small tile.
    expect(find.text('EN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('brand spine colours and short names', () {
    expect(bankBrand('First Abu Dhabi Bank').shortName, 'FAB');
    expect(bankBrand('mashreq').colour, const Color(0xFFF26522));
    expect(bankBrand('Example Bank').shortName, 'Example Bank');
    expect(bankBrand('Mashreq 24X7 Cashback').shortName, 'mashreq');
    expect(bankBrand('First Abu Dhabi Bank Cashback').shortName, 'FAB');
  });

  test('bank and shop logos default on, each with its own switch', () async {
    final logos = store();
    expect(logos.bankEnabled, isTrue);
    expect(logos.enabled, isTrue);
    await logos.setEnabled(false);
    expect(logos.logoFor('mashreq.com', bank: true), isNull);
    await logos.settle();
    expect(asked, ['mashreq.com']);
    expect(logos.logoFor('mashreq.com', bank: true), isNotNull);
    // With Shop logos off, a shop's website is never fetched.
    expect(logos.logoFor('example-shop.com'), isNull);
    await logos.settle();
    expect(asked, ['mashreq.com']);
    await logos.setBankEnabled(false);
    expect(logos.bankEnabled, isFalse);
    expect(logos.logoFor('adcb.com', bank: true), isNull);
    await logos.settle();
    expect(asked, ['mashreq.com']);
  });
}
