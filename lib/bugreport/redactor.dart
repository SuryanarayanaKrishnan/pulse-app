/// Strips anything that could identify a person or their money from text
/// that is about to go into a bug report.
///
/// It is deliberately blunt: a log line that loses a harmless digit is fine,
/// one that keeps an amount or a name is not. Rules run in order:
///
/// 1. quoted text (error messages echo the input that broke them);
/// 2. `field: value` pairs for money, merchant, contact and mail fields,
///    also when the field name is camelCase or snake_case (`merchantRaw`,
///    `payee_name`);
/// 3. emails, links, IBAN-like codes, phone numbers, currency amounts;
/// 4. references that mix letters and digits (`TXN8A7B9C`, a PAN like
///    `ABCDE1234F`);
/// 5. every remaining digit. Only the line and column of a Dart stack frame
///    (`file.dart:12:5`) and its `#3` frame number survive, so traces stay
///    useful;
/// 6. runs of two or more words in capitals (`CARREFOUR MOE`), the way bank
///    texts write shop names.
///
/// Running it twice gives the same result.
abstract final class Redactor {
  static final _quoted = RegExp(r'''"[^"\n]*"|'[^'\n]*'|`[^`\n]*`''');

  /// Field names whose values are removed. A name counts when it is one of
  /// these, when one of its camelCase or snake_case parts is
  /// (`merchantRaw`, `payee_name`), or when a one-part name starts or ends
  /// with one of four letters or more (`merchantraw`).
  static final _fieldNames = {
    ...'merchant merchants payee payer counterparty vendor store shop name '
            'firstname lastname fullname nickname contact contacts note notes '
            'memo description desc title label narration reference ref message '
            'body text sms address email phone mobile msisdn iban account '
            'accountnumber acct card pan last4 amount amt balance total price '
            'value spent limit income salary token password pass passphrase '
            'secret key code otp pin member owner household sender bank '
            'subject from policy folio'
        .split(' '),
  };
  // A name and its `:` or `=`. The value is matched separately, so a
  // harmless `type=x` does not hide a `note=` after it.
  static final _fieldKey = RegExp(
    '(?<![A-Za-z_\\-])([A-Za-z_][A-Za-z_\\-]*[0-9]*)(["\']?\\s*[:=]\\s*)',
  );
  static final _fieldValue = RegExp(r'(?!\[redacted\])[^,;\s}\]][^,;\n}\]]*');
  static final _camel = RegExp(r'(?<=[a-z0-9])(?=[A-Z])|[_\-]+');

  static bool _isField(String name) {
    final lower = name.toLowerCase();
    final compact = lower.replaceAll(RegExp(r'[_\-]'), '');
    if (_fieldNames.contains(compact)) return true;
    final parts = [
      for (final p in name.split(_camel))
        if (p.isNotEmpty) p.toLowerCase(),
    ];
    if (parts.any(_fieldNames.contains)) return true;
    if (parts.length != 1) return false;
    return _fieldNames.any(
      (f) => f.length >= 4 && (compact.startsWith(f) || compact.endsWith(f)),
    );
  }

  static String _redactFields(String s) {
    final out = StringBuffer();
    var pos = 0;
    for (final m in _fieldKey.allMatches(s)) {
      if (m.start < pos || !_isField(m[1]!)) continue;
      final v = _fieldValue.matchAsPrefix(s, m.end);
      if (v == null) continue;
      out
        ..write(s.substring(pos, m.end))
        ..write('[redacted]');
      pos = v.end;
    }
    if (pos == 0) return s;
    out.write(s.substring(pos));
    return out.toString();
  }

  static final _email = RegExp(
    r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)+',
  );
  static final _url = RegExp(
    r'(?:https?|ftp|pulse)://\S+',
    caseSensitive: false,
  );
  static final _iban = RegExp(
    r'\b[A-Za-z]{2}\p{Nd}{2}(?:[ \-]?[A-Za-z0-9]){10,30}\b',
    unicode: true,
  );
  static final _phone = RegExp(
    r'\+?\p{Nd}[\p{Nd} \-().]{5,}\p{Nd}',
    unicode: true,
  );
  static const _cur =
      r'(?:AED|USD|EUR|GBP|INR|SAR|QAR|KWD|BHD|OMR|PKR|Dhs?|Dirhams?|Rs\.?|'
      r'\$|€|£|₹|د\.إ)';
  static const _num = r'\p{Nd}[\p{Nd},.  ]*';
  static final _amount = RegExp(
    '(?:$_cur\\s?-?$_num)|(?:-?$_num\\s?$_cur(?![A-Za-z]))',
    caseSensitive: false,
    unicode: true,
  );
  // Two or more words in capitals, the first of two letters or more, as
  // bank texts write shop names ("CARREFOUR MOE", "SAMPLE TRADING L.L.C").
  static final _capitalRun = RegExp(
    r"(?<![\p{L}\p{Nd}])\p{Lu}{2,}(?:[ '&.\-]+\p{Lu}+)+(?![\p{L}\p{Nd}])",
    unicode: true,
  );
  // Six or more letters and digits, with at least one letter and two
  // digits: transaction references, policy and folio numbers, a PAN.
  static final _mixedRef = RegExp(
    r'(?<![\p{L}\p{Nd}])(?=[\p{L}\p{Nd}]*\p{L})(?=(?:\p{L}*\p{Nd}){2})'
    r'[\p{L}\p{Nd}]{6,}(?![\p{L}\p{Nd}])',
    unicode: true,
  );
  // Digits, except a stack frame's `.dart:line:col` and a leading `#frame`
  // (always ASCII digits in a real trace).
  static final _digits = RegExp(
    r'(\.dart:[0-9]+(?::[0-9]+)?(?![0-9]))|(^#[0-9]+(?![0-9]))|(\p{Nd}+)',
    multiLine: true,
    unicode: true,
  );

  static String redact(String input) {
    var s = input;
    s = s.replaceAll(_quoted, '[text]');
    s = _redactFields(s);
    s = s.replaceAll(_email, '[email]');
    s = s.replaceAll(_url, '[link]');
    s = s.replaceAll(_iban, '[iban]');
    s = s.replaceAllMapped(
      _phone,
      (m) => _digitCount(m[0]!) >= 7 ? '[phone]' : m[0]!,
    );
    // Keep the space or full stop that followed the number, so prose reads
    // "[amount] at" and not "[amount]at".
    s = s.replaceAllMapped(
      _amount,
      (m) => '[amount]${_trailing.firstMatch(m[0]!)?[0] ?? ''}',
    );
    s = s.replaceAll(_mixedRef, '[ref]');
    s = s.replaceAllMapped(_digits, (m) => m[3] != null ? '#' : m[0]!);
    // After the digits, so a second run finds nothing new.
    s = s.replaceAll(_capitalRun, '[text]');
    return s;
  }

  /// Also removes literal [terms] (names or merchants the caller knows are
  /// on screen), case-insensitively, before the general rules run.
  static String redactWith(String input, Iterable<String> terms) {
    var s = input;
    for (final t in terms) {
      final term = t.trim();
      if (term.length < 2) continue;
      s = s.replaceAll(
        RegExp(RegExp.escape(term), caseSensitive: false),
        '[text]',
      );
    }
    return redact(s);
  }

  /// For text a person typed (a bug report's note). Same rules as
  /// [redact], plus:
  ///
  /// * [terms] (merchant and account names the app already knows) are
  ///   removed as whole words, case-insensitively;
  /// * an apostrophe inside a word ("can't", "card's") is not read as a
  ///   quote, so ordinary sentences are not cut up.
  ///
  /// Running it twice gives the same result.
  static String redactNote(String input, {Iterable<String> terms = const []}) {
    var s = input.replaceAll(_inWordApostrophe, _apostropheMark);
    final known = _termPattern(terms);
    if (known != null) s = s.replaceAll(known, '[text]');
    s = redact(s);
    return s.replaceAll(_apostropheMark, "'");
  }

  // A private-use character stands in for in-word apostrophes while the
  // quote rule runs.
  static const _apostropheMark = '\uE000';
  static final _inWordApostrophe = RegExp(
    r"(?<=\p{L})'(?=\p{L})",
    unicode: true,
  );
  static final _trailing = RegExp(r'[,.\s]+$', unicode: true);

  /// One pattern for all [terms], longest first, matched as whole words.
  /// Terms under three characters are skipped (they would hit common words).
  static RegExp? _termPattern(Iterable<String> terms) {
    final list = {
      for (final t in terms)
        if (t.trim().length >= 3) t.trim().toLowerCase(),
    }.toList()..sort((a, b) => b.length.compareTo(a.length));
    if (list.isEmpty) return null;
    final alt = list.map(RegExp.escape).join('|');
    return RegExp(
      '(?<![\\p{L}\\p{Nd}])(?:$alt)(?![\\p{L}\\p{Nd}])',
      caseSensitive: false,
      unicode: true,
    );
  }

  static int _digitCount(String s) =>
      RegExp(r'\p{Nd}', unicode: true).allMatches(s).length;
}
