/// The website of each UAE card issuer / bank Pulse recognises, used only
/// to fetch its logo from Logo.dev (same opt-in, cache and privacy rules
/// as merchant logos: only the bank's public domain is sent, never an
/// account, card or amount).
///
/// Only issuers whose official domain is confirmed are listed. An issuer
/// not here keeps its monogram — a missing logo beats a wrong one.
/// Keys are normalised issuer names (see [bankLogoDomain]).
const bankDomains = <String, String>{
  'emirates nbd': 'emiratesnbd.com',
  'enbd': 'emiratesnbd.com',
  'emirates islamic': 'emiratesislamic.ae',
  'emirates islamic bank': 'emiratesislamic.ae',
  'mashreq': 'mashreq.com',
  'mashreq bank': 'mashreq.com',
  'mashreq neo': 'mashreq.com',
  'adcb': 'adcb.com',
  'abu dhabi commercial bank': 'adcb.com',
  'first abu dhabi bank': 'bankfab.com',
  'fab': 'bankfab.com',
  'adib': 'adib.ae',
  'abu dhabi islamic bank': 'adib.ae',
  'dubai islamic bank': 'dib.ae',
  'dib': 'dib.ae',
  'rakbank': 'rakbank.ae',
  'cbd': 'cbd.ae',
  'commercial bank of dubai': 'cbd.ae',
  'ajman bank': 'ajmanbank.ae',
  'sharjah islamic bank': 'sib.ae',
  'sib': 'sib.ae',
  'al hilal bank': 'alhilalbank.ae',
  'al hilal': 'alhilalbank.ae',
  'commercial bank international': 'cbiuae.com',
  'cbi': 'cbiuae.com',
  'hsbc': 'hsbc.ae',
  'citibank': 'citibank.ae',
  'citi': 'citibank.ae',
  'standard chartered': 'sc.com',
  'american express': 'americanexpress.com',
  'amex': 'americanexpress.com',
  'al masraf': 'almasraf.ae',
  'united arab bank': 'uab.ae',
  'uab': 'uab.ae',
  'aafaq islamic finance': 'aafaq.ae',
  'aafaq': 'aafaq.ae',
  'wio': 'wio.io',
  'wio bank': 'wio.io',
  'liv': 'liv.me',
  'tabby': 'tabby.ai',
  // Verified against Logo.dev 2026-12-13 (contact-sheet spot-check, #388):
  // each domain returns that issuer's own mark. Deem Finance is absent on
  // purpose: deemfinance.com returns an unrelated logo, so it keeps its
  // monogram rather than wear a wrong one.
  'dubai first': 'dubaifirst.com',
  'mawarid': 'mawarid.ae',
  'nbf': 'nbf.ae',
  'national bank of fujairah': 'nbf.ae',
  'nbq': 'nbq.ae',
  'national bank of umm al quwain': 'nbq.ae',
  'invest bank': 'investbank.ae',
  'ruya': 'ruya.ae',
  'ruya bank': 'ruya.ae',
};

String _normalise(String issuer) => issuer
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The domain whose logo stands for [issuer], or null when Pulse has no
/// confirmed domain for it (monogram fallback, nothing fetched).
String? bankLogoDomain(String issuer) {
  final key = _normalise(issuer);
  if (key.isEmpty) return null;
  final direct = bankDomains[key];
  if (direct != null) return direct;
  // "Emirates NBD Skywards" style labels: longest known prefix wins.
  String? best;
  var bestLen = 0;
  for (final e in bankDomains.entries) {
    if (key.startsWith('${e.key} ') && e.key.length > bestLen) {
      best = e.value;
      bestLen = e.key.length;
    }
  }
  return best;
}
