/// Ask Pulse questions about cars, fixed deposits, bonds, retirement
/// savings (PPF, EPF, NPS) and insurance policies (#584): "when does my FD
/// mature?", "how much is my car worth?", "when is my health insurance
/// renewal?". Read only: answered from the same holdings and policies the
/// Wealth tab shows, never changing anything.
///
/// Each holding is shown in its own currency, with the home currency after
/// it when the two differ and a rate is known.
library;

import '../engine/dates.dart';
import 'ask_currency.dart';
import 'assistant_tools.dart';

enum WealthKind { car, deposit, bond, retirement, policy }

/// One holding or policy, as plain data, so the answers stay testable
/// without Flutter. Money is minor units in [currency].
class WealthLine {
  const WealthLine({
    required this.kind,
    required this.name,
    required this.currency,
    this.valueMinor,
    this.maturesOn,
    this.maturityMinor,
    this.renewsOn,
    this.premiumMinor,
    this.premiumPerYear = 0,
    this.premiumLabel = '',
    this.purchasePriceMinor,
    this.purchasedOn,
    this.policyKind = '',
    this.scheme = '',
  });

  final WealthKind kind;

  /// What the person calls it: "Toyota Corolla", "ENBD fixed deposit",
  /// "Daman Enhanced".
  final String name;
  final String currency;

  /// Worth today (car, deposit, bond, retirement; a savings policy's cash
  /// value). Null when unknown.
  final int? valueMinor;

  /// Deposits, bonds, PPF and savings policies.
  final CalDate? maturesOn;

  /// What a deposit pays out on [maturesOn].
  final int? maturityMinor;

  /// Insurance renewal date.
  final CalDate? renewsOn;

  /// The premium per payment, how many payments a year (0 for one payment
  /// or none) and its plain label ("Yearly").
  final int? premiumMinor;
  final int premiumPerYear;
  final String premiumLabel;

  /// Cars: what it cost and when.
  final int? purchasePriceMinor;
  final CalDate? purchasedOn;

  /// Policies: the policy kind's wire value (health, motor, life_term,
  /// life_savings, home, travel, other).
  final String policyKind;

  /// Retirement: ppf, epf, nps, ssy, gratuity or other.
  final String scheme;
}

/// Where the assistant reads holdings and policies from. The real one is
/// `assistant_wealth_providers.dart`.
abstract interface class AssistantWealth {
  /// Every car, deposit, bond, retirement account and policy, valued on
  /// [today] (Dubai).
  Future<List<WealthLine>> lines(CalDate today);
}

// ---- reading the question ------------------------------------------------------

final _change = RegExp(
  r'\b(add|create|new|delete|remove|edit|update|set|change|rename|extend|close|cancel|log|record|claim)\b',
);
final _spendWord = RegExp(
  r'\b(spend|spent|spending|paid|bought|expenses?|cost me|fuel|petrol|parking|salik)\b',
);
final _whenAsk = RegExp(
  r'\b(when|mature|matures|maturing|maturity|renew|renews|renewal|renewing|expire|expires|expiring|expiry|ends?|due|date)\b',
);
final _valueAsk = RegExp(
  r'\b(worth|value|valued|how much (is|are)|how much do|resale|depreciat\w*)\b',
);
final _depositWord = RegExp(
  r'\b(fds?|fixed deposits?|term deposits?|deposits?)\b',
);
final _bondWord = RegExp(
  r'\b(bonds?|ncds?|debentures?|sgbs?|sukuks?|t ?bills?)\b',
);
final _retirementWord = RegExp(
  r'\b(ppf|epf|pf|nps|provident fund|sukanya|ssy|pension)\b',
);
final _carWord = RegExp(
  r'\b(car|cars|vehicle|vehicles|bike|motorbike|motorcycle|scooter)\b',
);
final _policyWord = RegExp(
  r'\b(insurance|insurances|insured|policy|policies|premium|premiums|cover)\b',
);

/// The policy kind a question names, by wire value, or null for any.
String? _policyKindAsked(String t) {
  if (RegExp(r'\b(health|medical|hospital)\b').hasMatch(t)) return 'health';
  if (RegExp(r'\b(motor|car|vehicle|bike|auto)\b').hasMatch(t)) return 'motor';
  if (RegExp(r'\b(life|term)\b').hasMatch(t)) return 'life';
  if (RegExp(r'\b(home|house|contents|property)\b').hasMatch(t)) return 'home';
  if (RegExp(r'\btravel\b').hasMatch(t)) return 'travel';
  return null;
}

bool _isKind(WealthLine l, String asked) =>
    asked == 'life' ? l.policyKind.startsWith('life') : l.policyKind == asked;

const _policyNoun = {
  'health': 'health insurance',
  'motor': 'car insurance',
  'life': 'life insurance',
  'home': 'home insurance',
  'travel': 'travel insurance',
};

/// True when [t] (lowered) is a read-only question about cars, deposits,
/// bonds, retirement savings or insurance that [wealthAsk] answers.
bool isWealthAsk(String t) {
  if (_change.hasMatch(t)) return false;
  // "How much did I spend on my car (insurance)?" is a spending question,
  // and a privacy policy is not an insurance one.
  if (_spendWord.hasMatch(t) || RegExp(r'\bprivacy\b').hasMatch(t)) {
    return false;
  }
  final about =
      _depositWord.hasMatch(t) ||
      _bondWord.hasMatch(t) ||
      _retirementWord.hasMatch(t) ||
      _carWord.hasMatch(t) ||
      _policyWord.hasMatch(t);
  if (!about) return false;
  return _whenAsk.hasMatch(t) ||
      _valueAsk.hasMatch(t) ||
      RegExp(r'^(show|list|what are|what is|whats|my)\b').hasMatch(t);
}

// ---- formatting ---------------------------------------------------------------

const _mon = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _date(CalDate d) => '${d.day} ${_mon[d.month - 1]} ${d.year}';

String _away(CalDate d, CalDate today) {
  final n = d.daysSince(today);
  if (n == 0) return 'today';
  if (n == 1) return 'tomorrow';
  if (n == -1) return 'yesterday';
  if (n > 0) return 'in $n days';
  return '${-n} days ago';
}

/// "AED 61,200", or "AED 61,200 (about ₹14,30,000)" when [currency] is not
/// the home currency and a rate is known.
String _amount(int minor, String currency, AssistantEnv env) {
  final own = askMinor(_whole(minor), currency: currency);
  final home = env.home.code;
  if (currency.toUpperCase() == home) return own;
  final m = env.money?.minorFrom(minor, currency);
  if (m == null) return own;
  return '$own (about ${askMinor(_whole(m), currency: home)})';
}

/// Rounded to whole units: these are estimates, not to the fils.
int _whole(int minor) => (minor / 100).round() * 100;

String _list(List<String> parts) => parts.length <= 1
    ? parts.join()
    : '${parts.take(parts.length - 1).join(', ')} and ${parts.last}';

// ---- the answers ----------------------------------------------------------------

/// Answers a wealth or insurance question from [wealth], or null when [t]
/// is not one (or there is nothing to read from).
Future<AssistantTurn?> wealthAsk(
  String t,
  AssistantEnv env, {
  required DateTime now,
  void Function(String step)? step,
}) async {
  final wealth = env.wealth;
  if (wealth == null || !isWealthAsk(t)) return null;
  final today = toDubaiDate(now);
  // Insurance first: "my car insurance renewal" is about the policy.
  if (_policyWord.hasMatch(t)) {
    step?.call('Checking your insurance');
    return _policies(t, await wealth.lines(today), today, env);
  }
  if (_depositWord.hasMatch(t)) {
    step?.call('Checking your fixed deposits');
    return _deposits(t, await wealth.lines(today), today, env);
  }
  if (_bondWord.hasMatch(t)) {
    step?.call('Checking your bonds');
    return _bonds(t, await wealth.lines(today), today, env);
  }
  if (_retirementWord.hasMatch(t)) {
    step?.call('Checking your retirement savings');
    return _retirement(t, await wealth.lines(today), today, env);
  }
  step?.call('Checking your car');
  return _cars(await wealth.lines(today), today, env);
}

AssistantTurn _say(String text) => AssistantTurn(text, const []);

// Soonest still to come first, then the ones already past (latest first).
int Function(WealthLine, WealthLine) _soonest(
  CalDate? Function(WealthLine) date,
  CalDate today,
) => (a, b) {
  final da = date(a), db = date(b);
  if (da == null || db == null) return da == null ? (db == null ? 0 : 1) : -1;
  final fa = da >= today, fb = db >= today;
  if (fa != fb) return fa ? -1 : 1;
  return fa ? da.compareTo(db) : db.compareTo(da);
};

AssistantTurn _policies(
  String t,
  List<WealthLine> all,
  CalDate today,
  AssistantEnv env,
) {
  final asked = _policyKindAsked(t);
  final noun = asked == null ? 'insurance policy' : _policyNoun[asked]!;
  final policies = [
    for (final l in all)
      if (l.kind == WealthKind.policy && (asked == null || _isKind(l, asked)))
        l,
  ];
  if (policies.isEmpty) {
    return _say(
      'You have no $noun saved in Pulse yet. Add it in Wealth, under '
      'Insurance, and I will tell you when it renews.',
    );
  }
  final maturity = RegExp(r'\bmatur').hasMatch(t);
  CalDate? dateOf(WealthLine l) =>
      maturity ? (l.maturesOn ?? l.renewsOn) : (l.renewsOn ?? l.maturesOn);
  policies.sort(_soonest(dateOf, today));
  String line(WealthLine l) {
    final d = dateOf(l);
    final verb = l.renewsOn != null && d == l.renewsOn
        ? (d! >= today ? 'renews' : 'was due to renew')
        : (d != null && d >= today ? 'matures' : 'matured');
    final when = d == null
        ? 'has no renewal date saved'
        : '$verb on ${_date(d)}, ${_away(d, today)}';
    final premium =
        l.premiumMinor == null || l.premiumMinor! <= 0 || l.premiumPerYear <= 0
        ? ''
        : '. Premium ${_amount(l.premiumMinor!, l.currency, env)} '
              '${_per(l.premiumPerYear)}';
    return '${l.name} $when$premium';
  }

  if (policies.length == 1) {
    final l = policies.first;
    final text = line(l);
    final tip = dateOf(l) == null
        ? ' Add the date on the policy in Wealth and I will remind you.'
        : '';
    return _say('Your $noun: $text.$tip');
  }
  final next = policies.first;
  final nd = dateOf(next);
  final head = nd != null && nd >= today
      ? 'You have ${policies.length} ${noun == 'insurance policy' ? 'insurance policies' : '$noun policies'}. '
            'Next: ${line(next)}.'
      : 'You have ${policies.length} ${noun == 'insurance policy' ? 'insurance policies' : '$noun policies'}.';
  return _say(
    [
      head,
      for (final l in policies.skip(nd != null && nd >= today ? 1 : 0))
        '${line(l)}.',
    ].join('\n'),
  );
}

String _per(int perYear) => switch (perYear) {
  12 => 'a month',
  4 => 'a quarter',
  2 => 'every 6 months',
  _ => 'a year',
};

AssistantTurn _deposits(
  String t,
  List<WealthLine> all,
  CalDate today,
  AssistantEnv env,
) {
  final fds = [
    for (final l in all)
      if (l.kind == WealthKind.deposit) l,
  ];
  if (fds.isEmpty) {
    return _say(
      'You have no fixed deposits saved in Pulse yet. Add one in Wealth and '
      'I will tell you when it matures.',
    );
  }
  fds.sort(_soonest((l) => l.maturesOn, today));
  final value = _valueAsk.hasMatch(t) && !_whenAsk.hasMatch(t);
  if (value) return _worth('fixed deposit', fds, env);
  String line(WealthLine l) {
    final d = l.maturesOn;
    if (d == null) return '${l.name} has no maturity date saved';
    final pays = l.maturityMinor == null
        ? ''
        : d >= today
        ? ', paying about ${_amount(l.maturityMinor!, l.currency, env)}'
        : ', worth about ${_amount(l.maturityMinor!, l.currency, env)} then';
    return d >= today
        ? '${l.name} matures on ${_date(d)}, ${_away(d, today)}$pays'
        : '${l.name} matured on ${_date(d)}$pays. Renewed or paid out? '
              'Update it in Wealth';
  }

  if (fds.length == 1) return _say('Your ${line(fds.first)}.');
  return _say(
    [
      'You have ${fds.length} fixed deposits. The next one to mature:',
      for (final l in fds) '${line(l)}.',
    ].join('\n'),
  );
}

AssistantTurn _bonds(
  String t,
  List<WealthLine> all,
  CalDate today,
  AssistantEnv env,
) {
  final bonds = [
    for (final l in all)
      if (l.kind == WealthKind.bond) l,
  ];
  if (bonds.isEmpty) {
    return _say(
      'You have no bonds saved in Pulse yet. Add one in Wealth and I will '
      'tell you when it matures.',
    );
  }
  bonds.sort(_soonest((l) => l.maturesOn, today));
  if (_valueAsk.hasMatch(t) && !_whenAsk.hasMatch(t)) {
    return _worth('bond', bonds, env);
  }
  String line(WealthLine l) {
    final d = l.maturesOn;
    if (d == null) return '${l.name} has no maturity date saved';
    return d >= today
        ? '${l.name} matures on ${_date(d)}, ${_away(d, today)}'
        : '${l.name} matured on ${_date(d)}';
  }

  if (bonds.length == 1) return _say('Your ${line(bonds.first)}.');
  return _say(
    [
      'You have ${bonds.length} bonds:',
      for (final l in bonds) '${line(l)}.',
    ].join('\n'),
  );
}

AssistantTurn _retirement(
  String t,
  List<WealthLine> all,
  CalDate today,
  AssistantEnv env,
) {
  final want = RegExp(r'\bppf\b').hasMatch(t)
      ? 'ppf'
      : RegExp(r'\b(epf|pf|provident fund)\b').hasMatch(t)
      ? 'epf'
      : RegExp(r'\bnps\b').hasMatch(t)
      ? 'nps'
      : RegExp(r'\b(sukanya|ssy)\b').hasMatch(t)
      ? 'ssy'
      : null;
  final noun = switch (want) {
    'ppf' => 'PPF account',
    'epf' => 'EPF account',
    'nps' => 'NPS account',
    'ssy' => 'Sukanya Samriddhi account',
    _ => 'retirement savings',
  };
  final rows = [
    for (final l in all)
      if (l.kind == WealthKind.retirement && (want == null || l.scheme == want))
        l,
  ];
  if (rows.isEmpty) {
    return _say('You have no $noun saved in Pulse yet. Add it in Wealth.');
  }
  rows.sort(_soonest((l) => l.maturesOn, today));
  if (_valueAsk.hasMatch(t) && !_whenAsk.hasMatch(t)) {
    return _worth(noun, rows, env);
  }
  String line(WealthLine l) {
    final d = l.maturesOn;
    final worth = l.valueMinor == null
        ? ''
        : '. It holds about ${_amount(l.valueMinor!, l.currency, env)} today';
    if (d == null) return '${l.name} has no maturity date saved$worth';
    return d >= today
        ? '${l.name} matures on ${_date(d)}, ${_away(d, today)}$worth'
        : '${l.name} matured on ${_date(d)}$worth';
  }

  if (rows.length == 1) return _say('Your ${line(rows.first)}.');
  return _say([for (final l in rows) '${line(l)}.'].join('\n'));
}

AssistantTurn _cars(List<WealthLine> all, CalDate today, AssistantEnv env) {
  final cars = [
    for (final l in all)
      if (l.kind == WealthKind.car) l,
  ];
  if (cars.isEmpty) {
    return _say(
      'You have no car saved in Pulse yet. Add it in Wealth and I will '
      'track what it is worth as it ages.',
    );
  }
  String line(WealthLine l) {
    final v = l.valueMinor;
    if (v == null) return '${l.name} has no value saved yet';
    final bought = l.purchasePriceMinor == null || l.purchasedOn == null
        ? ''
        : ', down from ${_amount(l.purchasePriceMinor!, l.currency, env)} '
              'when you bought it in ${_mon[l.purchasedOn!.month - 1]} '
              '${l.purchasedOn!.year}';
    return '${l.name} is worth about ${_amount(v, l.currency, env)} '
        'today$bought';
  }

  if (cars.length == 1) {
    return _say(
      'Your ${line(cars.first)}. That is an estimate from its age; set '
      "today's value on the car in Wealth if you have a quote.",
    );
  }
  return _say(
    [
      'You have ${cars.length} vehicles:',
      for (final l in cars) '${line(l)}.',
    ].join('\n'),
  );
}

/// "Your fixed deposits are worth about ₹12,40,000 today: ..." Totals are
/// in the home currency; each holding in its own.
AssistantTurn _worth(String noun, List<WealthLine> rows, AssistantEnv env) {
  final valued = [
    for (final l in rows)
      if (l.valueMinor != null) l,
  ];
  if (valued.isEmpty) {
    return _say('None of your ${noun}s has a value saved yet.');
  }
  String part(WealthLine l) =>
      '${l.name} ${_amount(l.valueMinor!, l.currency, env)}';
  if (valued.length == 1) {
    final l = valued.first;
    return _say(
      'Your ${l.name} is worth about '
      '${_amount(l.valueMinor!, l.currency, env)} today.',
    );
  }
  final home = env.home.code;
  var total = 0;
  var all = true;
  for (final l in valued) {
    final m = l.currency.toUpperCase() == home
        ? l.valueMinor
        : env.money?.minorFrom(l.valueMinor!, l.currency);
    if (m == null) {
      all = false;
    } else {
      total += m;
    }
  }
  final head = all
      ? 'Your ${noun}s are worth about ${askMinor(_whole(total), currency: home)} today'
      : 'Your ${noun}s today';
  return _say('$head: ${_list([for (final l in valued) part(l)])}.');
}
