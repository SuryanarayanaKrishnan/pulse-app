/// Insurance policies and claims (#542, #550, #551). Money is integer minor
/// units in the policy's own currency.
library;

import '../core/engine/dates.dart';

enum PolicyKind {
  health('health', 'Health'),
  lifeTerm('life_term', 'Life (term)'),
  lifeSavings('life_savings', 'Life (savings plan)'),
  motor('motor', 'Motor'),
  home('home', 'Home'),
  travel('travel', 'Travel'),
  other('other', 'Other');

  const PolicyKind(this.wire, this.label);
  final String wire, label;

  /// Only savings plans carry a cash value that counts in net worth.
  bool get canHoldValue => this == lifeSavings;

  static PolicyKind fromWire(String? w) =>
      values.where((k) => k.wire == w).firstOrNull ?? other;
}

enum PremiumFrequency {
  monthly('monthly', 'Monthly', 12),
  quarterly('quarterly', 'Quarterly', 4),
  halfYearly('half_yearly', 'Every 6 months', 2),
  yearly('yearly', 'Yearly', 1),
  single('single', 'One payment', 0),
  none('none', 'No premium', 0);

  const PremiumFrequency(this.wire, this.label, this.perYear);
  final String wire, label;
  final int perYear;

  static PremiumFrequency fromWire(String? w) =>
      values.where((k) => k.wire == w).firstOrNull ?? yearly;
}

/// Why a policy ended (#627): from the insurer's mail, or picked by the
/// person with "Mark as ended".
enum PolicyEndReason {
  surrendered,
  cancelled,
  lapsed;

  /// The word for "Mark Acme policy as surrendered?".
  String get word => switch (this) {
    PolicyEndReason.surrendered => 'surrendered',
    PolicyEndReason.cancelled => 'cancelled',
    PolicyEndReason.lapsed => 'lapsed',
  };

  /// "Surrendered", for a choice or a detail row.
  String get label => '${word[0].toUpperCase()}${word.substring(1)}';

  static PolicyEndReason? fromWire(Object? w) =>
      values.where((r) => r.name == w).firstOrNull;
}

/// Where an ended policy keeps its state, in [InsurancePolicy.details], so
/// no table changes (#627).
abstract final class PolicyEndKeys {
  /// The day it ended, as an ISO date. Present means ended.
  static const endedOn = 'endedOn';

  /// A [PolicyEndReason] name.
  static const endReason = 'endReason';

  /// A savings plan's cash value when it ended. It leaves net worth (the
  /// money was paid out or is gone) and comes back if the policy is marked
  /// active again.
  static const cashValueAtEnd = 'cashValueAtEnd';
}

class InsurancePolicy {
  const InsurancePolicy({
    required this.id,
    required this.kind,
    required this.insurer,
    this.planName = '',
    this.policyNumber = '',
    this.holder = '',
    this.members = const [],
    this.currency = 'AED',
    this.sumInsuredMinor,
    this.premiumMinor,
    this.premiumFrequency = PremiumFrequency.yearly,
    this.startOn,
    this.renewsOn,
    this.maturesOn,
    this.cashValueMinor,
    this.employerProvided = false,
    this.nominee = '',
    this.details = const {},
    this.filePaths = const [],
    this.notes = '',
    this.notificationId,
    this.owner = 'me',
    this.isPrivate = false,
  });

  final String id;
  final PolicyKind kind;
  final String insurer, planName, policyNumber, holder;
  final List<String> members;
  final String currency;
  final int? sumInsuredMinor, premiumMinor;
  final PremiumFrequency premiumFrequency;
  final CalDate? startOn, renewsOn, maturesOn;
  final int? cashValueMinor;
  final bool employerProvided;
  final String nominee;

  /// Type-specific details (health limits, motor insured value, linked ids).
  final Map<String, Object?> details;
  final List<String> filePaths;
  final String notes;
  final int? notificationId;
  final String owner;
  final bool isPrivate;

  /// The policy number with all but the last four characters hidden.
  String get maskedNumber {
    final n = policyNumber.replaceAll(RegExp(r'\s'), '');
    if (n.isEmpty) return '';
    // Short numbers show only their last character, so none is ever shown
    // whole outside its edit field.
    if (n.length <= 4) return '•••• ${n.substring(n.length - 1)}';
    return '•••• ${n.substring(n.length - 4)}';
  }

  /// Premium per year in minor units, or null when there is none.
  int? get yearlyPremiumMinor {
    final p = premiumMinor;
    if (p == null || premiumFrequency.perYear == 0) return null;
    return p * premiumFrequency.perYear;
  }

  /// The next date that matters: renewal, else maturity.
  CalDate? get nextDate => renewsOn ?? maturesOn;

  /// True once the policy has ended (surrendered, cancelled or lapsed): no
  /// reminders, nothing under Upcoming, left out of the totals.
  bool get isEnded => details.containsKey(PolicyEndKeys.endedOn);

  /// The day it ended, when it has and the day is readable.
  CalDate? get endedOn {
    final v = details[PolicyEndKeys.endedOn];
    if (v is! String) return null;
    try {
      return CalDate.parse(v);
    } on Object {
      return null;
    }
  }

  /// Why it ended, when it has and the reason is known.
  PolicyEndReason? get endReason =>
      PolicyEndReason.fromWire(details[PolicyEndKeys.endReason]);

  InsurancePolicy copyWith({
    PolicyKind? kind,
    String? insurer,
    String? planName,
    String? policyNumber,
    String? holder,
    List<String>? members,
    String? currency,
    int? sumInsuredMinor,
    int? premiumMinor,
    PremiumFrequency? premiumFrequency,
    CalDate? startOn,
    CalDate? renewsOn,
    CalDate? maturesOn,
    int? cashValueMinor,
    bool? employerProvided,
    String? nominee,
    Map<String, Object?>? details,
    List<String>? filePaths,
    String? notes,
    int? notificationId,
  }) => InsurancePolicy(
    id: id,
    kind: kind ?? this.kind,
    insurer: insurer ?? this.insurer,
    planName: planName ?? this.planName,
    policyNumber: policyNumber ?? this.policyNumber,
    holder: holder ?? this.holder,
    members: members ?? this.members,
    currency: currency ?? this.currency,
    sumInsuredMinor: sumInsuredMinor ?? this.sumInsuredMinor,
    premiumMinor: premiumMinor ?? this.premiumMinor,
    premiumFrequency: premiumFrequency ?? this.premiumFrequency,
    startOn: startOn ?? this.startOn,
    renewsOn: renewsOn ?? this.renewsOn,
    maturesOn: maturesOn ?? this.maturesOn,
    cashValueMinor: cashValueMinor ?? this.cashValueMinor,
    employerProvided: employerProvided ?? this.employerProvided,
    nominee: nominee ?? this.nominee,
    details: details ?? this.details,
    filePaths: filePaths ?? this.filePaths,
    notes: notes ?? this.notes,
    notificationId: notificationId ?? this.notificationId,
    owner: owner,
    isPrivate: isPrivate,
  );
}

enum ClaimStatus {
  submitted('submitted', 'Submitted'),
  infoRequested('info_requested', 'More info asked'),
  approved('approved', 'Approved'),
  paid('paid', 'Paid back'),
  rejected('rejected', 'Rejected');

  const ClaimStatus(this.wire, this.label);
  final String wire, label;
  bool get isOpen =>
      this == submitted || this == infoRequested || this == approved;

  static ClaimStatus fromWire(String? w) =>
      values.where((k) => k.wire == w).firstOrNull ?? submitted;
}

class InsuranceClaim {
  const InsuranceClaim({
    required this.id,
    required this.policyId,
    this.member = '',
    required this.claimedOn,
    this.currency = 'AED',
    required this.amountClaimedMinor,
    this.amountApprovedMinor,
    this.amountPaidMinor,
    this.status = ClaimStatus.submitted,
    this.paidTxId,
    this.notes = '',
  });

  final String id, policyId, member;
  final CalDate claimedOn;
  final String currency;
  final int amountClaimedMinor;
  final int? amountApprovedMinor, amountPaidMinor;
  final ClaimStatus status;
  final String? paidTxId;
  final String notes;

  InsuranceClaim copyWith({
    String? member,
    CalDate? claimedOn,
    int? amountClaimedMinor,
    int? amountApprovedMinor,
    int? amountPaidMinor,
    ClaimStatus? status,
    String? paidTxId,
    String? notes,
  }) => InsuranceClaim(
    id: id,
    policyId: policyId,
    member: member ?? this.member,
    claimedOn: claimedOn ?? this.claimedOn,
    currency: currency,
    amountClaimedMinor: amountClaimedMinor ?? this.amountClaimedMinor,
    amountApprovedMinor: amountApprovedMinor ?? this.amountApprovedMinor,
    amountPaidMinor: amountPaidMinor ?? this.amountPaidMinor,
    status: status ?? this.status,
    paidTxId: paidTxId ?? this.paidTxId,
    notes: notes ?? this.notes,
  );
}
