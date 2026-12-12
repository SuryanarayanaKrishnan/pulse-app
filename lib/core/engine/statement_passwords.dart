/// Statement PDF passwords that UAE banks build from the customer's own
/// details (birth date, mobile number, name). Pure Dart: the details come in,
/// candidate passwords go out; nothing is stored or logged here.
library;

import 'dates.dart';

/// What the user told Pulse once. Kept only in the device keychain.
class StatementDetails {
  const StatementDetails({
    this.birthDate,
    this.mobile,
    this.firstName,
    this.cardLast6,
  });
  final CalDate? birthDate;

  /// Digits only; the last four are what banks use.
  final String? mobile;

  /// As printed on the card.
  final String? firstName;

  /// Last six digits of the HSBC card (its statement password uses them).
  final String? cardLast6;

  bool get isEmpty =>
      birthDate == null &&
      (mobile == null || mobile!.isEmpty) &&
      (firstName == null || firstName!.isEmpty) &&
      (cardLast6 == null || cardLast6!.isEmpty);

  Map<String, String> toJson() => {
    if (birthDate != null) 'dob': birthDate!.toIso(),
    if (mobile != null && mobile!.isNotEmpty) 'mobile': mobile!,
    if (firstName != null && firstName!.isNotEmpty) 'name': firstName!,
    if (cardLast6 != null && cardLast6!.isNotEmpty) 'card6': cardLast6!,
  };

  static StatementDetails fromJson(Map<String, dynamic> j) => StatementDetails(
    birthDate: j['dob'] is String ? parseDate(j['dob'] as String) : null,
    mobile: j['mobile'] as String?,
    firstName: j['name'] as String?,
    cardLast6: j['card6'] as String?,
  );
}

/// Banks whose password is built from the customer's details, and how.
/// Verified against statements those banks sent (SIB, Mashreq, ENBD, Emirates
/// Islamic, HSBC) or the bank's own instructions (FAB; ADIB's e-statement
/// password notice on adib.com). Rules that only third-party sites publish
/// (ENBD account CIF, FAB account digits) are left out on purpose: the
/// ask-once password covers them (Muse #262).
const derivableBanks = {'sib', 'mashreq', 'enbd', 'eib', 'fab', 'hsbc', 'adib'};

String _two(int n) => n.toString().padLeft(2, '0');

/// Candidate passwords for [institution], most likely first. Empty when the
/// bank's pattern needs a detail that was not given.
List<String> derivedPasswords(String? institution, StatementDetails d) {
  final dob = d.birthDate;
  final digits = (d.mobile ?? '').replaceAll(RegExp(r'\D'), '');
  final name = (d.firstName ?? '').toLowerCase().replaceAll(
    RegExp(r'[^a-z]'),
    '',
  );
  final out = <String>[];
  void add(String? p) {
    if (p != null && p.isNotEmpty && !out.contains(p)) out.add(p);
  }

  String? ddmmyy() => dob == null
      ? null
      : '${_two(dob.day)}${_two(dob.month)}${_two(dob.year % 100)}';
  String? ddmmyyyy() =>
      dob == null ? null : '${_two(dob.day)}${_two(dob.month)}${dob.year}';
  String? nameDdmm() => dob == null || name.length < 3
      ? null
      : '${name.substring(0, name.length < 4 ? name.length : 4)}'
            '${_two(dob.day)}${_two(dob.month)}';

  switch (institution) {
    case 'sib':
      add(ddmmyy());
    case 'mashreq':
      add(ddmmyyyy());
    case 'enbd' || 'eib':
      final p = nameDdmm();
      add(p);
      if (p != null) {
        add('${p[0].toUpperCase()}${p.substring(1)}');
        add(p.toUpperCase());
      }
      // Issuer wording (Emirates Islamic): first 4 characters of the name
      // as embossed on the card, spaces not counted — punctuation and case
      // kept, e.g. AL-SAYED -> AL-S, O'BRIEN -> O'BR.
      final embossed = (d.firstName ?? '').replaceAll(RegExp(r'\s'), '');
      if (dob != null && embossed.length >= 3) {
        final head = embossed.substring(
          0,
          embossed.length < 4 ? embossed.length : 4,
        );
        add('$head${_two(dob.day)}${_two(dob.month)}');
      }
    case 'fab':
      if (dob != null && digits.length >= 4) {
        add('${dob.year}${digits.substring(digits.length - 4)}');
      }
    case 'adib':
      // First four letters of the name, lowercase, no spaces, then DDMMYY:
      // "ALI AHMED", 1 Feb 2001 -> alia010201.
      final yy = ddmmyy();
      if (yy != null && name.length >= 4) add('${name.substring(0, 4)}$yy');
    case 'hsbc':
      final card = (d.cardLast6 ?? '').replaceAll(RegExp(r'\D'), '');
      final yy = ddmmyy();
      if (yy != null && card.length >= 6) {
        add('$yy${card.substring(card.length - 6)}');
      }
    case null:
      for (final b in derivableBanks) {
        for (final p in derivedPasswords(b, d)) {
          add(p);
        }
      }
  }
  return out;
}
