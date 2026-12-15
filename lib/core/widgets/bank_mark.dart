import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../engine/merchant_monogram.dart';
import '../logos/bank_brand.dart';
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
        final bytes = logos.logoFor(domain, bank: true);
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
    // The bank's own short name beats initials when it fits the tile:
    // First Abu Dhabi Bank is FAB, never FB (#394 follow-up). Long
    // wordmarks (Emirates NBD) keep initials here; BankPlate typesets
    // those in full.
    final short = bankBrand(issuer).shortName;
    final label = short.length <= 4 && !short.contains(' ')
        ? short
        : m.initials;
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
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              label,
              textScaler: TextScaler.noScaling,
              maxLines: 1,
              style: TextStyle(
                fontSize:
                    size *
                    switch (label.length) {
                      1 => 0.44,
                      2 => 0.36,
                      3 => 0.30,
                      _ => 0.25,
                    },
                fontWeight: FontWeight.w600,
                height: 1,
                color: monogramInk(tint, fill, c),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The issuer plate: how a bank actually brands a card, not an avatar.
///
/// A wide white plate — like the printed bank name on a real card — with
/// a thin spine in the bank's own colour, its Logo.dev mark, and its
/// short wordmark typeset beside it. Wide, left-aligned, height-fixed:
/// it sits in the card face's identity band, heads a which-card row, or
/// labels a benefits shelf without ever reading as a circular profile
/// picture. When no logo has arrived (offline, bank logos off, unknown
/// domain) the plate still carries the typeset wordmark — never bare
/// initials. Silent to screen readers: nearby text names the bank.
class BankPlate extends StatelessWidget {
  const BankPlate({super.key, required this.issuer, this.height = 28});

  final String issuer;

  /// Plate height; width follows the wordmark (capped, ellipsised).
  final double height;

  @override
  Widget build(BuildContext context) {
    final brand = bankBrand(issuer);
    final domain = bankLogoDomain(issuer);
    final logos = MerchantLogos.instance;
    return ListenableBuilder(
      listenable: logos,
      builder: (context, _) => _plate(
        context,
        brand,
        domain == null ? null : logos.logoFor(domain, bank: true),
      ),
    );
  }

  Widget _plate(BuildContext context, BankBrand brand, Uint8List? bytes) {
    final c = context.pc;
    return ExcludeSemantics(
      child: Container(
        key: const Key('bank_plate'),
        height: height,
        constraints: const BoxConstraints(maxWidth: 168),
        decoration: BoxDecoration(
          // Always a light plate, even in dark mode / on dark card art:
          // bank wordmarks are drawn for white, like the real card.
          color: const Color(0xFFFFFFFF),
          borderRadius: BorderRadius.circular(height * 0.28),
          border: Border.all(color: c.border, width: 0.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.10),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(height * 0.28),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The issuer colour spine: identity at a glance in a stack.
              Container(
                key: const Key('bank_plate_spine'),
                width: 4,
                color: brand.colour,
              ),
              const SizedBox(width: 7),
              if (bytes != null) ...[
                Image.memory(
                  bytes,
                  key: const Key('bank_plate_logo'),
                  height: height * 0.62,
                  width: height * 0.62,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (context, _, _) => const SizedBox.shrink(),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  brand.shortName,
                  key: const Key('bank_plate_name'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: height * 0.46,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    height: 1,
                    color: const Color(0xFF17211B),
                  ),
                ),
              ),
              const SizedBox(width: 9),
            ],
          ),
        ),
      ),
    );
  }
}
