import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/merchant_dictionary.dart';
import 'package:pulse/core/logos/brand_domains.dart';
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
    String? d(String raw, [SpendCategory c = SpendCategory.other]) =>
        merchantLogoDomain(raw, c);

    test('a recognised shop is looked up by its website only', () {
      expect(
        d('CARREFOUR MOE DUBAI', SpendCategory.groceries),
        'carrefouruae.com',
      );
      expect(d('Talabat', SpendCategory.dining), 'talabat.com');
    });

    test('raw bank, SMS and email strings are cleaned to the brand', () {
      expect(d('CARREFOUR MOE DUBAI AE'), 'carrefouruae.com');
      expect(d('TALABAT*ORDER 8812'), 'talabat.com');
      expect(d('SQ *SHAKE SHACK'), 'shakeshack.com');
      expect(d('A Payment To Five Guys'), 'fiveguys.com');
      expect(d('Virgin Megastore - Mirdif'), 'virginmegastore.ae');
      expect(d('7-Eleven 0423 Business Bay'), '7-eleven.com');
      expect(d('Geant Hypermarket Ibn Battuta'), 'geantuae.com');
    });

    test('Arabic shop names find the same brand', () {
      expect(d('كارفور'), 'carrefouruae.com');
    });

    test('short brand words only match the whole name', () {
      expect(d('Mango'), 'mango.com');
      expect(d('MANGO TREE RESTAURANT'), isNull);
      expect(d('Ace'), 'aceuae.com');
      expect(d('ACE CAFE KARAMA'), isNull);
    });

    test(
      'unknown shops, people, health and moves of money ask for nothing',
      () {
        expect(d('Zuma', SpendCategory.dining), isNull);
        expect(d('Ahmed K'), isNull);
        expect(d('Ravi Restaurant'), isNull);
        expect(d('Aster Pharmacy', SpendCategory.health), isNull);
        expect(d('LIFE PHARMACY DXB'), isNull);
        expect(d('City Dental Clinic'), isNull);
        expect(d('BOOTS DXB', SpendCategory.shopping), isNull);
        expect(d('Careem', SpendCategory.cardPayments), isNull);
        expect(d('ATM Withdrawal'), isNull);
      },
    );

    test('a more specific name wins over the group it belongs to', () {
      expect(d('YOUTUBE PREMIUM'), 'youtube.com');
      expect(d('DUBAI TAXI'), 'dubaitaxi.ae');
      expect(d('AL BAIK DUBAI MALL'), 'albaik.com');
      expect(d('البيك'), 'albaik.com');
    });

    test('lookalikes never wear another business logo', () {
      expect(d('COSTA CRUISES'), isNull);
      expect(d('SUBWAY STATION KIOSK'), isNull);
      expect(d('AMAZON WEB SERVICES'), isNull);
      expect(d('PARKIN PARKING'), 'parkin.ae');
      expect(d('BOOTS SHOES'), isNull);
      expect(d('MAX RESTAURANT'), isNull);
      expect(d('VIVA TELECOM'), isNull);
      expect(d('LULU EXCHANGE'), isNull);
      expect(d('NESTO HYPERMARKET AL NAHDA'), 'nestogroup.com');
      expect(d('نستو هايبر ماركت'), 'nestogroup.com');
      expect(d('PAYTABS*SPINNEYS JUMEIRAH'), 'spinneys.com');
      expect(d('SEPHORA DUBAI MALL'), 'sephora.com');
      expect(d('APPLE PHARMACY'), isNull);
      expect(d('COSTA COFFEE MOE'), 'costa.co.uk');
      expect(d('SUBWAY'), 'subway.com');
    });

    test('UAE shops #391 did not carry resolve by alias (#388)', () {
      expect(d('PICKL JLT', SpendCategory.dining), 'eatpickl.com');
      expect(d('CINNABON MIRDIF', SpendCategory.dining), 'cinnabon.com');
      expect(d('WAGAMAMA DUBAI MALL', SpendCategory.dining), 'wagamama.com');
      expect(
        d('WEST ZONE SUPERMARKET', SpendCategory.groceries),
        'westzonegroup.com',
      );
      expect(d('NESTO HYPERMARKET', SpendCategory.groceries), 'nestogroup.com');
      expect(d('SHARJAH COOP', SpendCategory.groceries), 'sharjahcoop.ae');
      expect(
        d('SPLASH FASHIONS', SpendCategory.shopping),
        'splashfashions.com',
      );
      expect(d('SPLASH', SpendCategory.shopping), 'splashfashions.com');
      expect(d('SPLASH PARK', SpendCategory.entertainment), isNull);
      expect(d('HALA TAXI', SpendCategory.transport), 'halaride.com');
      // EPPCO wore ENOC's logo before; it is its own brand.
      expect(d('EPPCO', SpendCategory.transport), 'eppco.com');
      expect(d('CAFU', SpendCategory.transport), 'cafu.com');
      expect(d('DUOLINGO'), 'duolingo.com');
      expect(d('SKI DUBAI', SpendCategory.entertainment), 'skidxb.com');
      expect(d('ATLANTIS THE PALM', SpendCategory.travel), 'atlantis.com');
      expect(d('ناندوز', SpendCategory.dining), 'nandos.com');
      expect(d('سيفورا', SpendCategory.shopping), 'sephora.com');
      expect(d('أديداس', SpendCategory.shopping), 'adidas.com');
    });

    test('more lookalikes keep their initials (#388)', () {
      expect(d('BOOTS SHOES', SpendCategory.shopping), isNull);
      expect(d('MAX RESTAURANT', SpendCategory.dining), isNull);
      expect(d('MAX FASHION', SpendCategory.shopping), 'maxfashion.com');
      expect(d('VIVA TELECOM', SpendCategory.utilities), isNull);
      expect(d('LULU EXCHANGE'), isNull);
    });

    test('every brand website is a bare host', () {
      final host = RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$');
      for (final MapEntry(:key, :value) in brandDomains.entries) {
        expect(host.hasMatch(key), isTrue, reason: key);
        expect(value, isNotEmpty, reason: key);
      }
      for (final latin in arabicBrandNames.values) {
        expect(
          brandDomains.values.any((names) => names.contains(latin)),
          isTrue,
          reason: 'Arabic name points at no brand: $latin',
        );
      }
    });

    test('no health shop in the dictionary gets a logo', () {
      for (final e in rawMerchantDictionary.where((e) => e.$2 == 'health')) {
        expect(d(e.$1), isNull, reason: e.$1);
      }
    });
  });

  group('the logo store', () {
    test('on by default when nothing was chosen', () async {
      SharedPreferences.setMockInitialValues({});
      final s = store();
      await s.load();
      expect(s.enabled, isTrue);
    });

    test('an old "Not now" keeps logos off: nothing is fetched', () async {
      SharedPreferences.setMockInitialValues({
        MerchantLogos.promptPrefsKey: true,
      });
      final s = store();
      await s.load();
      expect(s.enabled, isFalse);
      expect(s.logoFor('talabat.com'), isNull);
      await s.settle();
      expect(service.asked, isEmpty);
    });

    test('turned off in Settings stays off after a restart', () async {
      SharedPreferences.setMockInitialValues({});
      await store().setEnabled(false);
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
      // Logos are on by default; start this one off so the first build
      // does no file work inside the test's fake clock.
      await tester.runAsync(() => s.setEnabled(false));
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

  group('Everything found prompt', () {
    test('no prompt while logos are on by default', () {
      final s = store();
      expect(s.enabled, isTrue);
      expect(s.showPrompt, isFalse);
    });

    test('turning on answers the prompt', () async {
      final s = store();
      await s.setEnabled(true);
      expect(s.showPrompt, isFalse);
      expect(s.enabled, isTrue);
    });

    test('no prompt without a key', () {
      MerchantLogos.debugAvailable = false;
      expect(store().showPrompt, isFalse);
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

    testWidgets('with a key, Shop logos is a switch that starts on', (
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
      expect(tester.widget<Switch>(sw).value, isTrue);
      await tester.tap(sw);
      await app.settle(2);
      expect(tester.widget<Switch>(sw).value, isFalse);
      expect(s.enabled, isFalse);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });
  });
}
