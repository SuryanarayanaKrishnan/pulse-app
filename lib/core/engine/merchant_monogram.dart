/// Merchant monogram: the offline fallback when no bundled logo exists.
///
/// Nummo-style rows are scannable because every merchant has a recognisable
/// mark. Pulse bundles logos for top UAE merchants (separate ticket); for
/// everything else this gives a stable, colourful initials tile computed
/// on-device from the cleaned merchant name — no network fetch, so merchant
/// names never leave the phone. Pure and deterministic for tests.
library;

import 'merchants.dart';

/// Words that carry no identity and never contribute initials.
const _noise = {
  'THE',
  'AND',
  'OF',
  'UAE',
  'DUBAI',
  'ABU',
  'DHABI',
  'LLC',
  'LTD',
  'FZ',
  'FZE',
  'MOE',
  'MALL',
  'BRANCH',
  'STORE',
  'SHOP',
  'ONLINE',
  'PAYMENT',
  'PURCHASE',
};

class MerchantMonogram {
  const MerchantMonogram(this.initials, this.colourIndex);

  /// One or two upper-case letters, e.g. `C` or `VO`.
  final String initials;

  /// Stable index into the UI palette (0..[paletteSize]-1). Same merchant,
  /// same colour, every launch and device. Colour is decoration only —
  /// initials carry the identity, so it is never colour-only.
  final int colourIndex;

  static const paletteSize = 8;

  @override
  bool operator ==(Object other) =>
      other is MerchantMonogram &&
      other.initials == initials &&
      other.colourIndex == colourIndex;

  @override
  int get hashCode => Object.hash(initials, colourIndex);

  @override
  String toString() => 'MerchantMonogram($initials, $colourIndex)';
}

/// Monogram for a raw descriptor or display name. Synthetic examples:
/// `CARREFOUR MOE` -> C, `Vox Cinemas` -> VC, `e&` -> E, `` -> ?.
MerchantMonogram merchantMonogram(String raw) {
  final cleaned = cleanDescriptor(raw);
  final words = cleaned
      .split(RegExp(r'[^A-Z0-9]+'))
      .where((w) => w.isNotEmpty && !_noise.contains(w))
      .toList();
  final arabic = cleaned
      .split(RegExp(r'[^\u0600-\u06FF]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final String initials;
  if (words.isEmpty && arabic.isNotEmpty) {
    // An Arabic name wears its own first letters, never '?'.
    initials = arabic.take(2).map((w) => w.substring(0, 1)).join();
  } else if (words.isEmpty) {
    initials = '?';
  } else if (words.length == 1) {
    initials = words.first.substring(0, 1);
  } else {
    initials = '${words[0][0]}${words[1][0]}';
  }
  // FNV-1a over the cleaned name: stable across runs/platforms (unlike
  // String.hashCode), so a merchant keeps its colour forever.
  var hash = 0x811c9dc5;
  for (final unit in (words.isEmpty ? cleaned : words.first).codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  // FNV's low bits spread poorly, so a modulo of 8 put most merchants on two
  // or three colours. Mix the high bits down first (a standard integer
  // finaliser) so neighbouring rows rarely share a colour.
  hash ^= hash >> 16;
  hash = (hash * 0x45d9f3b) & 0xffffffff;
  hash ^= hash >> 16;
  return MerchantMonogram(initials, hash % MerchantMonogram.paletteSize);
}
