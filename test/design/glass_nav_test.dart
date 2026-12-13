import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/router/app_shell.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';

/// Curved-glass floating nav guard.
///
/// The capsule is translucent, so label ink must stay WCAG AA over the
/// worst content that can scroll underneath it (pure black / pure white),
/// in every palette. Geometry must keep every tab target >= 48pt even on
/// a 320pt-wide phone, and the occupied height the split pill and tips
/// clear by must include the floating gap.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Color _over(Color fg, double alpha, Color bg) => Color.lerp(bg, fg, alpha)!;

void main() {
  setUp(() => PulseTheme.useGoogleFonts = false);

  const palettes = <String, PulseColors>{
    'sageLight': PulseColors.sageLight,
    'sageDark': PulseColors.sageDark,
    'stoneLight': PulseColors.stoneLight,
    'stoneDark': PulseColors.stoneDark,
  };

  for (final MapEntry(key: name, value: c) in palettes.entries) {
    test('$name glass label ink is AA over black and white content', () {
      for (final alpha in [
        AppShellItems.glassAlphaTop,
        AppShellItems.glassAlphaBottom,
      ]) {
        for (final under in [Colors.black, Colors.white]) {
          final glass = _over(c.surface, alpha, under);
          for (final ink in [c.textPrimary, c.textSecondary]) {
            expect(
              _contrast(ink, glass),
              greaterThanOrEqualTo(4.5),
              reason: '$name alpha=$alpha under=$under ink=$ink',
            );
          }
          // Selected icon hue: non-text floor.
          for (final hue in c.tabs) {
            expect(
              _contrast(hue, glass),
              greaterThanOrEqualTo(3),
              reason: '$name alpha=$alpha under=$under hue=$hue',
            );
          }
        }
      }
    });
  }

  test('tab targets stay >= 48pt on a 320pt phone', () {
    final segment = (320 - AppShellItems.sideGap * 2) / 5;
    expect(segment, greaterThanOrEqualTo(48));
  });

  testWidgets('barHeight includes capsule plus floating gap', (tester) async {
    late double bar;
    late double capsule;
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: Builder(
          builder: (context) {
            bar = AppShellItems.barHeight(context);
            capsule = AppShellItems.capsuleHeight(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(capsule, greaterThanOrEqualTo(56));
    expect(bar, capsule + AppShellItems.bottomGap);
  });
}
