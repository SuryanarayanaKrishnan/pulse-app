/// Which currency a captured payment books in (#580).
///
/// 1. A capture that names its currency keeps it ("USD 20", "Rs. 500").
/// 2. A bank text or email from a bank whose home country is known keeps the
///    bank's currency: a UAE bank books AED, an Indian bank books INR.
/// 3. Only an amount with no currency at all (voice "spent 50 on lunch", an
///    Apple Pay Shortcut that passed no currency, a quick add) falls back to
///    the person's home currency.
library;

import '../engine/institutions.dart';

/// Indian banks, by the names and keys they come in as (lower case, letters
/// and digits only, as [normName] gives them).
const _indianBankNames = {
  'hdfc',
  'hdfcbank',
  'icici',
  'icicibank',
  'sbi',
  'statebankofindia',
  'sbicard',
  'sbicards',
  'axis',
  'axisbank',
  'kotak',
  'kotakmahindrabank',
  'kotakbank',
  'indusind',
  'indusindbank',
  'yesbank',
  'idfc',
  'idfcfirst',
  'idfcfirstbank',
  'bankofbaroda',
  'bob',
  'pnb',
  'punjabnationalbank',
  'canarabank',
  'canara',
  'unionbank',
  'unionbankofindia',
  'federalbank',
  'aubank',
  'ausmallfinancebank',
  'rblbank',
  'rbl',
  'idbi',
  'idbibank',
  'bankofindia',
  'indianbank',
  'southindianbank',
};

/// Indian bank SMS headers ("VM-HDFCBK", "AD-ICICIB", "JD-SBIINB"): the six
/// letter code after the operator prefix.
const _indianSenderCodes = {
  'HDFCBK',
  'HDFCBN',
  'ICICIB',
  'ICICIT',
  'SBIINB',
  'SBIPSG',
  'SBICRD',
  'CBSSBI',
  'AXISBK',
  'AXISCC',
  'KOTAKB',
  'INDUSB',
  'YESBNK',
  'IDFCFB',
  'BOBTXN',
  'BOBCRD',
  'PNBSMS',
  'CANBNK',
  'UNIONB',
  'FEDBNK',
  'AUBANK',
  'RBLBNK',
  'IDBIBK',
};

final _indianHeader = RegExp(r'^[A-Z]{2}-([A-Z]{6})(?:-[A-Z])?$');

/// The currency a bank's own alerts are in, or null when the bank is not
/// known. [institution] is a bank key or name; [sender] an SMS sender.
String? bankCurrencyFor({String? institution, String? sender}) {
  final inst = institution?.trim();
  if (inst != null && inst.isNotEmpty) {
    final n = normName(inst);
    if (_indianBankNames.contains(n)) return 'INR';
    // Every bank in the registry is a UAE bank.
    if (institutions.get(inst) != null ||
        institutions.resolveKey(inst) != null) {
      return 'AED';
    }
  }
  final s = sender?.trim().toUpperCase();
  if (s != null && s.isNotEmpty) {
    final code = _indianHeader.firstMatch(s)?.group(1) ?? s;
    if (_indianSenderCodes.contains(code)) return 'INR';
    if (institutions.fromSender(s) != null) return 'AED';
  }
  return null;
}

/// The currency to book a capture in: what it [stated], else the bank's own
/// currency, else [home].
String captureCurrency({
  String? stated,
  String? institution,
  String? sender,
  required String home,
}) {
  final s = stated?.trim().toUpperCase();
  if (s != null && s.isNotEmpty) return s;
  return bankCurrencyFor(institution: institution, sender: sender) ??
      home.toUpperCase();
}
