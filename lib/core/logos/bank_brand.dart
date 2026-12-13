import 'package:material_ui/material_ui.dart';

/// How a bank presents itself on a card: a short wordmark name and its
/// brand colour, used for the issuer plate (see BankPlate). Colours are
/// the banks' public brand colours, used only as a thin spine/accent —
/// never as a full-bleed fill that could clash with card art or fail AA
/// behind text. Unknown issuers get a calm neutral spine and their own
/// name typeset, so the plate still reads as a bank plate, not initials.
class BankBrand {
  const BankBrand(this.shortName, this.colour);
  final String shortName;
  final Color colour;
}

const _brands = <String, BankBrand>{
  'emirates nbd': BankBrand('Emirates NBD', Color(0xFF003DA5)),
  'enbd': BankBrand('Emirates NBD', Color(0xFF003DA5)),
  'emirates islamic': BankBrand('Emirates Islamic', Color(0xFF006A4E)),
  'emirates islamic bank': BankBrand('Emirates Islamic', Color(0xFF006A4E)),
  'mashreq': BankBrand('mashreq', Color(0xFFF26522)),
  'mashreq bank': BankBrand('mashreq', Color(0xFFF26522)),
  'mashreq neo': BankBrand('mashreq neo', Color(0xFFF26522)),
  'adcb': BankBrand('ADCB', Color(0xFFC8102E)),
  'abu dhabi commercial bank': BankBrand('ADCB', Color(0xFFC8102E)),
  'first abu dhabi bank': BankBrand('FAB', Color(0xFF003087)),
  'fab': BankBrand('FAB', Color(0xFF003087)),
  'adib': BankBrand('ADIB', Color(0xFF00594F)),
  'abu dhabi islamic bank': BankBrand('ADIB', Color(0xFF00594F)),
  'dubai islamic bank': BankBrand('Dubai Islamic', Color(0xFF007A3D)),
  'dib': BankBrand('Dubai Islamic', Color(0xFF007A3D)),
  'rakbank': BankBrand('RAKBANK', Color(0xFFD22630)),
  'cbd': BankBrand('CBD', Color(0xFF005EB8)),
  'commercial bank of dubai': BankBrand('CBD', Color(0xFF005EB8)),
  'ajman bank': BankBrand('Ajman Bank', Color(0xFF7A1E5A)),
  'sharjah islamic bank': BankBrand('Sharjah Islamic', Color(0xFF006341)),
  'sib': BankBrand('Sharjah Islamic', Color(0xFF006341)),
  'al hilal bank': BankBrand('Al Hilal', Color(0xFF00A19A)),
  'al hilal': BankBrand('Al Hilal', Color(0xFF00A19A)),
  'commercial bank international': BankBrand('CBI', Color(0xFF002D62)),
  'cbi': BankBrand('CBI', Color(0xFF002D62)),
  'hsbc': BankBrand('HSBC', Color(0xFFDB0011)),
  'citibank': BankBrand('citi', Color(0xFF2557D6)),
  'citi': BankBrand('citi', Color(0xFF2557D6)),
  'standard chartered': BankBrand('Standard Chartered', Color(0xFF0473EA)),
  'american express': BankBrand('AMEX', Color(0xFF016FD0)),
  'amex': BankBrand('AMEX', Color(0xFF016FD0)),
  'wio': BankBrand('Wio', Color(0xFF6C2BD9)),
  'wio bank': BankBrand('Wio', Color(0xFF6C2BD9)),
  'liv': BankBrand('Liv', Color(0xFF00B2A9)),
  'tabby': BankBrand('tabby', Color(0xFF3E7C4F)),
};

String _normalise(String issuer) => issuer
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The plate identity for [issuer]: known short name + brand colour, or
/// the issuer's own name with a neutral spine.
BankBrand bankBrand(String issuer) {
  final key = _normalise(issuer);
  final direct = _brands[key];
  if (direct != null) return direct;
  // Full card labels ("Mashreq 24X7 Cashback"): longest known prefix wins,
  // matching bankLogoDomain, so plate and logo agree.
  BankBrand? best;
  var bestLen = 0;
  for (final e in _brands.entries) {
    if (key.startsWith('${e.key} ') && e.key.length > bestLen) {
      best = e.value;
      bestLen = e.key.length;
    }
  }
  return best ?? BankBrand(issuer.trim(), const Color(0xFF5A6B62));
}
