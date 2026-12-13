import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../engine/merchant_monogram.dart';
import '../logos/bank_domains.dart';
import '../logos/merchant_logos.dart';
import '../theme/tokens.dart';
import 'merchant_mark.dart' show monogramInk;

/// A bank's own logo (Logo.dev, same opt-in/cache as shop logos) on a
/// tile: white in the light theme, a dark tile in the dark theme so the
/// mark sits calmly on dark surfaces, hairline edge either way. Until a
/// logo arrives — offline, logos off, or no confirmed domain for the
/// issuer — the bank's monogram stands in, AA ink on its series tint.
/// Silent to screen readers: the row's title names the bank.
class BankMark extends StatelessWidget {
  const BankMark({
    super.key,
    required this.issuer,
    this.size = 36,
    this.fallback,
  });

  final String issuer;
  final double size;

  /// Shown instead of the monogram when there is no logo (logos off, no
  /// known domain, or not fetched yet), such as a card's own small picture.
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final domain = bankLogoDomain(issuer);
    if (domain == null) return _monogram(context);
    final logos = MerchantLogos.instance;
    return ListenableBuilder(
      listenable: logos,
      builder: (context, _) {
        final bytes = logos.logoFor(domain);
        if (bytes == null) return _monogram(context);
        return _logo(context, bytes);
      },
    );
  }

  Widget _logo(BuildContext context, Uint8List bytes) {
    final c = context.pc;
    final radius = BorderRadius.circular(size * 0.3);
    return ExcludeSemantics(
      child: Container(
        key: const Key('bank_logo'),
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.14),
        decoration: BoxDecoration(
          // Dark tile in dark mode, white tile in light: bank marks are
          // mostly colour/white glyphs that read on both with padding.
          color: c.isDark ? const Color(0xFF1C1F1D) : const Color(0xFFFFFFFF),
          borderRadius: radius,
          border: Border.all(color: c.border, width: 0.5),
        ),
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (context, _, _) => _monogram(context),
        ),
      ),
    );
  }

  Widget _monogram(BuildContext context) {
    if (fallback != null) return fallback!;
    final c = context.pc;
    final m = merchantMonogram(issuer);
    final series = c.isDark ? PulseColors.seriesDark : PulseColors.seriesLight;
    final tint = series[m.colourIndex % series.length];
    final fill = tint.withValues(alpha: c.isDark ? 0.30 : 0.20);
    return ExcludeSemantics(
      child: Container(
        key: const Key('bank_mark'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(size * 0.3),
        ),
        child: Text(
          m.initials,
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          style: TextStyle(
            fontSize: size * (m.initials.length > 1 ? 0.36 : 0.44),
            fontWeight: FontWeight.w600,
            height: 1,
            color: monogramInk(tint, fill, c),
          ),
        ),
      ),
    );
  }
}
