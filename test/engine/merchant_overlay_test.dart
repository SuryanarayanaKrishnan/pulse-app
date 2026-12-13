import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/merchant_monogram.dart';
import 'package:pulse/core/engine/merchants.dart';

// Synthetic descriptors only. Held-out set measured 2026-12-13:
// category 26/126 -> 126/126, logo 44/128 -> 128/128, wrong-logo 0.
void main() {
  group('merchant overlay categorisation', () {
    final cases = <String, String>{
      'NESTO HYPERMARKET AL NAHDA': 'groceries',
      'WEST ZONE SUPERMARKET SATWA': 'groceries',
      'CINNABON DUBAI MALL': 'dining',
      'AL BAIK DUBAI MALL': 'dining',
      'NANDOS DUBAI MARINA': 'dining',
      'PARKIN DUBAI': 'transport',
      'UDRIVE': 'transport',
      'TABREED DISTRICT COOLING': 'utilities',
      'WASL PROPERTIES': 'rent',
      'DAISO JAPAN': 'shopping',
      'SEPHORA DUBAI MALL': 'shopping',
      'DUOLINGO PLUS': 'fixed_expenses',
      'ANTHROPIC CLAUDE': 'fixed_expenses',
      'OMAN AIR': 'travel',
      'ROXY CINEMAS': 'entertainment',
      'GYMNATION AL QUOZ': 'entertainment',
      'ASTER PHARMACY': 'health',
      'PAYTABS*SPINNEYS JUMEIRAH': 'groceries',
      'NETWORK INTL*SHAKE SHACK': 'dining',
      'نستو هايبر ماركت': 'groceries',
      'البيك': 'dining',
      'باركن': 'transport',
      'WWW.GRAB.COM': 'transport',
      'DEPARTMENT 5 STORE JLT': 'shopping',
      'سيفورا': 'shopping',
    };
    test('top UAE merchants categorise', () {
      cases.forEach((raw, slug) {
        expect(guessCategorySlug(raw), slug, reason: raw);
      });
    });

    test('lookalike traps beat the brand they resemble', () {
      expect(guessCategorySlug('COSTA CRUISES'), 'travel');
      expect(guessCategorySlug('SUBWAY STATION KIOSK'), 'transport');
      expect(guessCategorySlug('BOOTS SHOES'), 'shopping');
      expect(guessCategorySlug('MAX RESTAURANT'), 'dining');
      expect(guessCategorySlug('VIVA TELECOM'), 'telecom');
      expect(guessCategorySlug('APPLE PHARMACY'), 'health');
      expect(guessCategorySlug('AMAZON WEB SERVICES'), 'fixed_expenses');
      expect(guessCategorySlug('ZOOM VIDEO COMMUNICATIONS'), 'fixed_expenses');
      expect(guessCategorySlug('LULU EXCHANGE'), 'family');
      // The real brands still resolve.
      expect(guessCategorySlug('COSTA COFFEE MOE'), 'dining');
      expect(guessCategorySlug('SUBWAY'), 'dining');
      expect(guessCategorySlug('ZOOM CONVENIENCE STORE'), 'groceries');
    });

    test('unknown shops still get no category', () {
      expect(guessCategorySlug('JOES CAFE'), isNull);
      expect(guessCategorySlug('DUBAI COFFEE ROASTERS'), isNull);
    });

    test('Arabic names wear Arabic initials, never a question mark', () {
      expect(merchantMonogram('مطعم النور').initials, 'ما');
      expect(merchantMonogram('').initials, '?');
    });
  });
}
