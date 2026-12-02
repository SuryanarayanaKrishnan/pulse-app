import 'welcome_offers.dart' show offerEvidence, OfferEvidence;

/// How much to trust a card fact right now, and the one line that says why.
///
/// Inputs are the fact's own source and the date a person last read that
/// source (`verified_on`), plus the optional `source_status` content pack the
/// weekly watcher publishes (last time the bank's page was read, and whether
/// it changed since the fact was verified).
enum FreshnessLevel {
  /// Read from the bank's own page recently and nothing has changed.
  fresh,

  /// Read from the bank, but a while ago.
  aging,

  /// The bank's page changed (or could not be read) since: figures may be off.
  needsCheck,

  /// Only a comparison site, or no source at all.
  unverified,
}

/// After this many days a bank-sourced fact is shown as "a while ago".
const factAgingAfterDays = 45;

/// What the watcher last saw for one card's official pages.
class SourceStatus {
  const SourceStatus({required this.status, this.readOn, this.changedOn});

  /// `ok`, `changed`, `unreadable` or `blocked` (the bank's site refuses our
  /// automatic checks, so someone has to look by hand).
  final String status;
  final DateTime? readOn;
  final DateTime? changedOn;

  static SourceStatus? tryParse(Object? raw) {
    if (raw is! Map || raw['status'] is! String) return null;
    return SourceStatus(
      status: raw['status']! as String,
      readOn: DateTime.tryParse('${raw['read_on'] ?? ''}'),
      changedOn: DateTime.tryParse('${raw['changed_on'] ?? ''}'),
    );
  }
}

/// Per-card statuses from the `source_status` pack (null when none).
Map<String, SourceStatus> sourceStatusFromPack(Map<String, Object?>? pack) {
  final cards = pack?['cards'];
  if (cards is! Map) return const {};
  return {
    for (final e in cards.entries)
      if (e.key is String) e.key as String: ?SourceStatus.tryParse(e.value),
  };
}

class FactFreshness {
  const FactFreshness(this.level, this.label, {this.detail});
  final FreshnessLevel level;

  /// e.g. "Verified from Mashreq site, 3 days ago".
  final String label;

  /// A second line when something needs the reader's attention.
  final String? detail;
}

String _ago(int days) => days <= 0
    ? 'today'
    : days == 1
    ? 'yesterday'
    : days < 60
    ? '$days days ago'
    : '${(days / 30).floor()} months ago';

/// The freshness of a fact from [issuer], read from [sourceUrl] on
/// [checkedOn]. [status] is the watcher's note for the card, if any.
FactFreshness factFreshness({
  required String issuer,
  required String? sourceUrl,
  required DateTime? checkedOn,
  required DateTime now,
  SourceStatus? status,
}) {
  final evidence = offerEvidence(sourceUrl, checkedOn);
  if (evidence == OfferEvidence.unverified) {
    return const FactFreshness(
      FreshnessLevel.unverified,
      'Not verified yet',
      detail: 'No bank source on file. Confirm with the bank.',
    );
  }
  final today = DateTime(now.year, now.month, now.day);
  final days = today
      .difference(DateTime(checkedOn!.year, checkedOn.month, checkedOn.day))
      .inDays;
  if (evidence == OfferEvidence.aggregator) {
    return FactFreshness(
      FreshnessLevel.unverified,
      'From a comparison site, ${_ago(days)}',
      detail: 'Not the bank. Confirm with the bank.',
    );
  }
  final label = 'Verified from $issuer site, ${_ago(days)}';
  if (status != null && status.status == 'changed') {
    return FactFreshness(
      FreshnessLevel.needsCheck,
      label,
      detail:
          'The bank updated its page since. We are re-checking these terms.',
    );
  }
  if (status != null && status.status == 'blocked') {
    return FactFreshness(
      FreshnessLevel.needsCheck,
      label,
      detail:
          "This bank's site blocks our automatic checks, so we cannot confirm "
          'these terms are still current. Confirm with the bank.',
    );
  }
  if (status != null && status.status == 'unreadable') {
    return FactFreshness(
      FreshnessLevel.aging,
      label,
      detail: 'We could not re-read the bank page this week.',
    );
  }
  if (days > factAgingAfterDays) {
    return FactFreshness(
      FreshnessLevel.aging,
      label,
      detail: 'A while ago. Confirm with the bank before relying on it.',
    );
  }
  return FactFreshness(FreshnessLevel.fresh, label);
}

/// Freshness of a combo: when it was last confirmed, and where from.
/// [cardStatuses] are the watcher notes for the cards it uses; a changed bank
/// page on any of them means the combo's figures may be stale.
FactFreshness comboFreshness({
  required DateTime? lastConfirmed,
  required List<String> sourceUrls,
  required DateTime now,
  Iterable<SourceStatus?> cardStatuses = const [],
}) {
  if (lastConfirmed == null || sourceUrls.isEmpty) {
    return const FactFreshness(
      FreshnessLevel.unverified,
      'Not confirmed against a source yet',
    );
  }
  final today = DateTime(now.year, now.month, now.day);
  final days = today
      .difference(
        DateTime(lastConfirmed.year, lastConfirmed.month, lastConfirmed.day),
      )
      .inDays;
  final host = Uri.tryParse(sourceUrls.first)?.host.replaceFirst('www.', '');
  final label =
      'Confirmed ${_ago(days)}${host == null || host.isEmpty ? '' : ' from $host'}';
  if (cardStatuses.any((s) => s?.status == 'changed')) {
    return FactFreshness(
      FreshnessLevel.needsCheck,
      label,
      detail: 'A bank page for one of these cards changed since. We are re-checking.',
    );
  }
  if (days > factAgingAfterDays) {
    return FactFreshness(
      FreshnessLevel.aging,
      label,
      detail: 'A while ago. Confirm with the bank before relying on it.',
    );
  }
  return FactFreshness(FreshnessLevel.fresh, label);
}
