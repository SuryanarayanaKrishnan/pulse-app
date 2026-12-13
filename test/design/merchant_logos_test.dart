import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/merchant_dictionary.dart';
import 'package:pulse/core/logos/merchant_domains.dart';
import 'package:pulse/core/logos/merchant_logos.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../qa/harness.dart';

// Synthetic merchant names and a 2x2 test PNG only. No test reaches the
// network: every store here gets a fake fetch.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEElEQVR4nGP4z8AARAwQCgAf'
  '7gP9i18U1AAAAABJRU5ErkJggg==',
);

class _FakeService {
  final asked = <String>[];
  Uint8List? Function(String domain) answer = (_) => _png;
  bool offline = false;

  Future<Uint8List?> call(String domain) async {
    asked.add(domain);
    if (offline) throw const SocketException('offline');
    return answer(domain);
  }
}

void main() {
  late Directory dir;
  late _FakeService service;
  var now = DateTime(2026, 12, 13, 9);

  MerchantLogos store() => MerchantLogos(
    fetch: service.call,
    cacheDir: () async => dir,
    now: () => now,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('logos');
    service = _FakeService();
    now = DateTime(2026, 12, 13, 9);
    MerchantLogos.debugAvailable = true;
  });
  tearDown(() {
    MerchantLogos.debugAvailable = null;
    MerchantLogos.instance = MerchantLogos();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  group('which shops are asked about', () {
    test('a recognised shop is looked up by its website only', () {
      expect(
        merchantLogoDomain('CARREFOUR MOE DUBAI', SpendCategory.groceries),
        'carrefouruae.com',
      );
      expect(
        merchantLogoDomain('Talabat', SpendCategory.dining),
        'talabat.com',
      );
    });

    test('unknown shops, health and moves of money ask for nothing', () {
      expect(merchantLogoDomain('Zuma', SpendCategory.dining), isNull);
      expect(
        merchantLogoDomain('Aster Pharmacy', SpendCategory.health),
        isNull,
      );
      expect(merchantLogoDomain('BOOTS DXB', SpendCategory.shopping), isNull);
      expect(merchantLogoDomain('Careem', SpendCategory.cardPayments), isNull);
    });

    test('UAE shops beyond the dictionary resolve by alias', () {
      expect(
        merchantLogoDomain('AL BAIK DUBAI MALL', SpendCategory.dining),
        'albaik.com',
      );
      expect(
        merchantLogoDomain('SEPHORA MOE', SpendCategory.shopping),
        'sephora.ae',
      );
      expect(
        merchantLogoDomain('PARKIN PARKING', SpendCategory.transport),
        'parkin.ae',
      );
      expect(
        merchantLogoDomain('DUBAI TAXI', SpendCategory.transport),
        'dtc.gov.ae',
      );
      expect(
        merchantLogoDomain('YOUTUBE PREMIUM', SpendCategory.other),
        'youtube.com',
      );
      expect(merchantLogoDomain('البيك', SpendCategory.dining), 'albaik.com');
      expect(
        merchantLogoDomain('FEWA BILL', SpendCategory.utilities),
        'fewa.gov.ae',
      );
    });

    test('lookalikes never wear another shop logo', () {
      expect(merchantLogoDomain('COSTA CRUISES', SpendCategory.travel), isNull);
      expect(
        merchantLogoDomain('SUBWAY STATION KIOSK', SpendCategory.dining),
        isNull,
      );
      expect(
        merchantLogoDomain('APPLEBEES MOE', SpendCategory.dining),
        'applebees.com',
      );
      expect(
        merchantLogoDomain('AMAZON WEB SERVICES', SpendCategory.other),
        'aws.amazon.com',
      );
      expect(
        merchantLogoDomain('LULU EXCHANGE', SpendCategory.other),
        'luluexchange.com',
      );
    });

    test('every entry is a real dictionary name and a bare website', () {
      final names = {for (final e in rawMerchantDictionary) e.$1};
      final host = RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$');
      for (final MapEntry(:key, :value) in merchantDomains.entries) {
        expect(names, contains(key), reason: 'not in the dictionary: $key');
        expect(host.hasMatch(value), isTrue, reason: value);
      }
      for (final e in rawMerchantDictionary.where((e) => e.$2 == 'health')) {
        expect(merchantDomains.containsKey(e.$1), isFalse, reason: e.$1);
      }
    });
  });

  group('the logo store', () {
    test('off by default: nothing is fetched', () async {
      final s = store();
      await s.load();
      expect(s.enabled, isFalse);
      expect(s.logoFor('talabat.com'), isNull);
      await s.settle();
      expect(service.asked, isEmpty);
    });

    test('a build without a Logo.dev key never fetches', () async {
      MerchantLogos.debugAvailable = false;
      final s = store();
      await s.setEnabled(true);
      expect(s.logoFor('talabat.com'), isNull);
      await s.settle();
      expect(service.asked, isEmpty);
    });

    test('fetched once, then kept on the phone', () async {
      final s = store();
      await s.setEnabled(true);
      expect(s.logoFor('talabat.com'), isNull);
      await s.settle();
      expect(s.logoFor('talabat.com'), _png);
      expect(File('${dir.path}/talabat.com.png').existsSync(), isTrue);

      // A new launch reads it from the phone.
      final again = store();
      await again.load();
      expect(again.enabled, isTrue);
      again.logoFor('talabat.com');
      await again.settle();
      expect(again.logoFor('talabat.com'), _png);
      expect(service.asked, ['talabat.com']);

      // After 30 days it is asked for again.
      now = now.add(const Duration(days: 31));
      final later = store();
      await later.load();
      later.logoFor('talabat.com');
      await later.settle();
      expect(service.asked, ['talabat.com', 'talabat.com']);
    });

    test('a shop with no logo is not asked again for a week', () async {
      service.answer = (_) => null;
      final s = store();
      await s.setEnabled(true);
      s.logoFor('du.ae');
      await s.settle();
      expect(s.logoFor('du.ae'), isNull);
      await s.settle();
      final again = store();
      await again.load();
      again.logoFor('du.ae');
      await again.settle();
      expect(service.asked, ['du.ae']);
    });

    test('something that is not a PNG is not shown', () async {
      service.answer = (_) => Uint8List.fromList(utf8.encode('<html>'));
      final s = store();
      await s.setEnabled(true);
      s.logoFor('noon.com');
      await s.settle();
      expect(s.logoFor('noon.com'), isNull);
    });

    test('offline keeps the initials and tries again later', () async {
      service.offline = true;
      final s = store();
      await s.setEnabled(true);
      s.logoFor('salik.ae');
      await s.settle();
      expect(s.logoFor('salik.ae'), isNull);
      await s.settle();
      expect(service.asked, ['salik.ae']);

      service.offline = false;
      now = now.add(const Duration(minutes: 11));
      s.logoFor('salik.ae');
      await s.settle();
      expect(s.logoFor('salik.ae'), _png);
    });

    test('turning it off deletes the saved logos', () async {
      final s = store();
      await s.setEnabled(true);
      s.logoFor('ikea.com');
      await s.settle();
      expect(dir.existsSync(), isTrue);
      await s.setEnabled(false);
      expect(dir.existsSync(), isFalse);
      expect(s.logoFor('ikea.com'), isNull);
    });
  });

  group('the mark on a row', () {
    Widget host(Widget child) => MaterialApp(
      theme: PulseTheme.light,
      home: Scaffold(body: Center(child: child)),
    );
    setUp(() => PulseTheme.useGoogleFonts = false);

    testWidgets('initials until the logo is on the phone, then the logo', (
      tester,
    ) async {
      final s = store();
      MerchantLogos.instance = s;
      await tester.pumpWidget(
        host(
          const MerchantMark(
            merchant: 'TALABAT DUBAI',
            category: SpendCategory.dining,
          ),
        ),
      );
      expect(find.byKey(const Key('merchant_mark')), findsOneWidget);
      // File and network work runs outside the test's fake clock.
      await tester.runAsync(() async {
        await s.setEnabled(true);
        s.logoFor('talabat.com');
        await s.settle();
      });
      await tester.pump();
      expect(find.byKey(const Key('merchant_logo')), findsOneWidget);
      expect(find.byKey(const Key('merchant_mark')), findsNothing);
      expect(service.asked, ['talabat.com']);
    });

    testWidgets('a clinic keeps its initials and is never asked about', (
      tester,
    ) async {
      final s = store();
      MerchantLogos.instance = s;
      await tester.runAsync(() => s.setEnabled(true));
      await tester.pumpWidget(
        host(
          const MerchantMark(
            merchant: 'MEDCARE HOSPITAL',
            category: SpendCategory.health,
          ),
        ),
      );
      await tester.runAsync(s.settle);
      await tester.pump();
      expect(find.byKey(const Key('merchant_mark')), findsOneWidget);
      expect(service.asked, isEmpty);
    });
  });

  group('Settings', () {
    testWidgets('the switch is hidden without a Logo.dev key', (tester) async {
      MerchantLogos.debugAvailable = false;
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/settings/look',
      );
      await app.settle(4);
      expect(find.byKey(const Key('settings_shop_logos')), findsNothing);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });

    testWidgets('with a key, Shop logos is a switch that starts off', (
      tester,
    ) async {
      final s = store();
      MerchantLogos.instance = s;
      final app = await launchApp(
        tester,
        data: QaData.demo,
        location: '/settings/look',
      );
      await app.settle(4);
      final sw = find.byKey(const Key('settings_shop_logos_switch'));
      expect(sw, findsOneWidget);
      expect(tester.widget<Switch>(sw).value, isFalse);
      await tester.tap(sw);
      await app.settle(2);
      expect(tester.widget<Switch>(sw).value, isTrue);
      expect(s.enabled, isTrue);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });
  });
}
