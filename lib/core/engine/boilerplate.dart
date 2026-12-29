/// The lines banks print under every mail, whatever it is about: security
/// advice, legal words, how to call. They hold the words of codes, limits and
/// payments not made, and say nothing about this one (#706).
///
/// Pure Dart, no Flutter and no I/O.
library;

final _boiler = RegExp(
  // Codes and passwords the bank says it never asks for.
  r'\bwill never (?:ask|call|request|contact|send)\b|\bnever (?:ask|asks|request)\b|^(?:important|security tip|reminder|note|tip|please note)?\s*[:\-]?\s*(?:never|do not|don.t|please (?:do not|never)|kindly do not) (?:ever )?(?:share|disclose|reveal|click|reply|respond|open)\b'
  r'|\b(?:always type (?:our|the)|type our web address|links in unexpected|suspicious (?:messages?|e-?mails?|calls?|activity)|asking for your (?:banking|card|account)|banking details, hang up)\b'
  // Legal and postal lines.
  r'|\bthis (?:e-?mail|message)(?: and any| was| is|,)|\bin(?:formation)? contained in this\b|\b(?:in error|intended (?:solely|only)|confidential)\b|\bunauthori[sz]ed (?:copying|use|disclosure|access)\b|\baccepts? no (?:liability|responsibility)\b|\bstrictly prohibited\b|\bviruses\b|\b(?:automated|automatically generated|system.generated|auto.generated)\b|\b(?:replies to this|this mailbox|unmonitored|not monitored)\b'
  r'|\b(?:licen[sc]ed|regulated) (?:and regulated )?by\b|\ball rights reserved\b|\bcopyright\b|©|\bregistered office\b|\bp\.? ?o\.? box\b|\bterms (?:and|&) conditions\b'
  // What to do if something is wrong.
  r'|^if (?:you (?:did not|didn.t|do not|don.t|have not|haven.t|have any|need|receive|recogni[sz]e|suspect|believe|think|wish|would like|no longer)|this (?:was|is|wasn)|the)\b(?![\s\S]*\b(?:will|would) (?:be )?(?:credit|debit|charg|deduct))'
  r'|\b(?:for (?:assistance|help|support|enquiries|queries|questions|more information|details)|need help|questions\?|call us|contact us|(?:call|contact) (?:our|the) (?:call|contact|customer)|visit (?:our|us|www)|customer (?:care|service|support)|24.?/.?7|toll.?free)\b'
  // Why the mail was sent at all, and what comes on paper later.
  r'|^you(?:.ve| have)? (?:asked us to|can change|can (?:manage|update|view|turn)|are receiving|received this|re receiving)\b|^you(?:.re| are) receiving\b|\bwill (?:appear|show|be shown|be reflected) (?:on|in) your (?:next |monthly |card )?statement\b'
  r'|^(?:thank you for (?:banking|choosing|being)|thanks for (?:banking|choosing)|(?:kind |best |warm )?regards|sincerely|yours (?:sincerely|faithfully))\b',
  caseSensitive: false,
);
final _figures = RegExp(
  r'\b(?:AED|Dhs?|USD|EUR|GBP|INR|Rs|SAR|QAR|PKR|PHP|EGP)\.?\s?\d|\d\s?(?:AED|USD|EUR|GBP|INR)\b|[xX*•]{2,}\s?\d{3,4}\b|\bending (?:with |in )?\d{3,4}\b',
);
final _split = RegExp(
  r'(?<=[.!?])(?<!\b(?:Rs|Dhs|No|Mr|Ms|Mrs|Dr|Ref|Acct?|P\.O|P|Inc|Ltd|St)\.)(?<!\b[A-Z]\.)\s+|\s*\n+\s*',
);

/// Where such a line starts with no full stop before it: "Receipt No. :
/// 6650921 Regards, ... Important: never share".
final _runsOn = RegExp(
  r'\s+(?=(?:(?:Kind |Best |Warm )?[Rr]egards,|Important\s*:|Security (?:tip|advice)\s*:|This is an? (?:automat|system)|You(?:.re| are) receiving this|This e-?mail (?:and|is|was)|For (?:assistance|queries|enquiries|help),|Replies to this|The amount in UAE|If you (?:did not|do not|have any|recogni)))|(?<=[\u0600-\u06FF\d])\s+(?=Dear [A-Z])',
);
final _ended = RegExp(r'[.!?:,]$');
final _onlyArabic = RegExp('^[^A-Za-z]*[\u0600-\u06FF][^A-Za-z]*\$');

/// [text] without those lines. The first sentence always stays, and so does
/// any that names an amount or an account.
String withoutBoilerplate(String text) {
  final parts = text
      .replaceAllMapped(_runsOn, (m) => '\n')
      .split(_split)
      .where((s) => s.trim().isNotEmpty)
      .toList();
  if (parts.length < 2) return text;
  final kept = [
    for (final (i, s) in parts.indexed)
      if (i == 0 ||
          _figures.hasMatch(s) ||
          !(_boiler.hasMatch(s.trim()) ||
              (_onlyArabic.hasMatch(s) && !s.contains(RegExp(r'\d')))))
        s.trim(),
  ];
  if (kept.length == parts.length) return text;
  // On one line, each still a sentence of its own.
  return [
    for (final (i, s) in kept.indexed)
      i == kept.length - 1 || _ended.hasMatch(s) ? s : '$s.',
  ].join(' ');
}
