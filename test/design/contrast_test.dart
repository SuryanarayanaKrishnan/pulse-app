import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/core/widgets/forest_card.dart';
import 'package:pulse/core/widgets/primary_button.dart';

/// WCAG contrast guard for the design tokens (issues #275, #278).
///
/// Every colour that carries text must reach AA (>= 4.5:1) on every
/// surface it can sit on, in all four palettes (sage/stone x light/dark).
/// Chart marks must reach the non-text floor (>= 3:1). Ratios are
/// computed from the token constants themselves, so a future palette
/// tweak that drops below the floor fails here instead of shipping.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

void main() {
  setUpAll(() => PulseTheme.useGoogleFonts = false);

  const palettes = <String, PulseColors>{
    'sageLight': PulseColors.sageLight,
    'sageDark': PulseColors.sageDark,
    'stoneLight': PulseColors.stoneLight,
    'stoneDark': PulseColors.stoneDark,
  };

  for (final MapEntry(key: name, value: c) in palettes.entries) {
    group(name, () {
      final surfaces = <String, Color>{
        'bg': c.bg,
        'surface': c.surface,
        'surfaceElevated': c.surfaceElevated,
      };
      final textTokens = <String, Color>{
        'textPrimary': c.textPrimary,
        'textSecondary': c.textSecondary,
        'textTertiary': c.textTertiary,
        'accent': c.accent,
        'positive': c.positive,
        'negative': c.negative,
        'warning': c.warning,
        for (var i = 0; i < c.tabs.length; i++) 'tabs[$i]': c.tabs[i],
      };

      test('text tokens meet WCAG AA 4.5:1 on every surface', () {
        for (final token in textTokens.entries) {
          for (final surface in surfaces.entries) {
            expect(
              _contrast(token.value, surface.value),
              greaterThanOrEqualTo(4.5),
              reason:
                  '$name ${token.key} ${_hex(token.value)} on '
                  '${surface.key} ${_hex(surface.value)}',
            );
          }
        }
      });

      test('onAccent meets AA on accent', () {
        expect(_contrast(c.onAccent, c.accent), greaterThanOrEqualTo(4.5));
      });

      test('text hierarchy steps down primary > secondary > tertiary', () {
        expect(
          _contrast(c.textPrimary, c.bg),
          greaterThan(_contrast(c.textSecondary, c.bg)),
        );
        expect(
          _contrast(c.textSecondary, c.bg),
          greaterThan(_contrast(c.textTertiary, c.bg)),
        );
      });

      test('chart marks meet the 3:1 non-text floor', () {
        // TrendBars past bars (chartMuted), the planned line
        // (textTertiary) and the calm on-track colour.
        for (final mark in <String, Color>{
          'chartMuted': c.chartMuted,
          'textTertiary': c.textTertiary,
          'calm': c.calm,
          'accent': c.accent,
        }.entries) {
          for (final surface in [c.bg, c.surface]) {
            expect(
              _contrast(mark.value, surface),
              greaterThanOrEqualTo(3),
              reason: '$name ${mark.key} ${_hex(mark.value)}',
            );
          }
        }
      });

      test('switch thumb and track meet the 3:1 non-text floor', () {
        final sw = PulseTheme.build(c).switchTheme;
        Color at(WidgetStateProperty<Color?>? p, Set<WidgetState> s) =>
            p!.resolve(s)!;
        const on = {WidgetState.selected};
        const off = <WidgetState>{};
        // On: thumb against the green track, track against the page.
        expect(
          _contrast(at(sw.thumbColor, on), at(sw.trackColor, on)),
          greaterThanOrEqualTo(3),
          reason: '$name switch on thumb',
        );
        // Off: the outline marks the track, the thumb sits on the track.
        for (final surface in [c.bg, c.surface]) {
          expect(
            _contrast(at(sw.trackOutlineColor, off), surface),
            greaterThanOrEqualTo(3),
            reason: '$name switch off outline',
          );
        }
        expect(
          _contrast(at(sw.thumbColor, off), at(sw.trackColor, off)),
          greaterThanOrEqualTo(3),
          reason: '$name switch off thumb',
        );
      });

      test('snack bar content and action meet AA on its background', () {
        final snack = PulseTheme.build(c).snackBarTheme;
        expect(
          _contrast(snack.contentTextStyle!.color!, snack.backgroundColor!),
          greaterThanOrEqualTo(4.5),
          reason: '$name snackBar content',
        );
        expect(
          _contrast(snack.actionTextColor!, snack.backgroundColor!),
          greaterThanOrEqualTo(4.5),
          reason: '$name snackBar action',
        );
      });

      test('buttons on the forest card meet AA in every corner', () {
        // ForestCard runs from the band to a touch of the accent, with a
        // soft white light in the top corner; check both ends, lit.
        final on = ForestCard.paletteFor(c);
        final end = Color.lerp(c.band, c.accent, c.isDark ? 0.08 : 0.16)!;
        final glow = Colors.white.withValues(alpha: c.isDark ? 0.06 : 0.1);
        final cards = <String, Color>{
          'start': c.band,
          'end': end,
          'lit start': Color.alphaBlend(glow, c.band),
          'lit end': Color.alphaBlend(glow, end),
        };
        for (final card in cards.entries) {
          final quiet = Color.alphaBlend(
            PrimaryButton.forestSecondaryFill,
            card.value,
          );
          expect(
            _contrast(on.textPrimary, quiet),
            greaterThanOrEqualTo(4.5),
            reason: '$name secondary button label on ${card.key}',
          );
          expect(
            _contrast(on.onAccent, on.accent),
            greaterThanOrEqualTo(4.5),
            reason: '$name primary button label on ${card.key}',
          );
        }
      });
    });
  }
}
