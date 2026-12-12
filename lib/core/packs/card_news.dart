/// One item of card news from the `card_news` content pack: a reviewed offer
/// change or bonus, or a welcome offer about to end. Built daily on the
/// backend from the card data, so it updates without an app build.
class CardNewsItem {
  const CardNewsItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.cardIds,
    required this.confidence,
    this.date,
    this.validUntil,
    this.url,
  });

  final String id;

  /// `offer_change`, `bonus` or `offer_ending`.
  final String kind;
  final String title;
  final String body;
  final List<String> cardIds;

  /// `reported`, `corroborated` or `verified`.
  final String confidence;

  /// When it was last confirmed (or the end date, for `offer_ending`).
  final DateTime? date;
  final DateTime? validUntil;

  /// Optional https source link.
  final String? url;

  bool get isEnding => kind == 'offer_ending';

  /// Plain words for how sure the source is.
  String get confidenceLabel => switch (confidence) {
    'verified' => 'Checked against the bank',
    'corroborated' => 'Several members report it',
    _ => 'One member reports it',
  };

  static const kinds = {'offer_change', 'bonus', 'offer_ending'};

  /// Null for anything malformed, of an unknown kind, or already over.
  static CardNewsItem? tryParse(Object? raw, DateTime today) {
    if (raw is! Map) return null;
    final id = raw['id'], kind = raw['kind'];
    final title = raw['title'], body = raw['body'];
    if (id is! String || id.isEmpty) return null;
    if (kind is! String || !kinds.contains(kind)) return null;
    if (title is! String || title.isEmpty || body is! String) return null;
    final until = raw['valid_until'] is String
        ? DateTime.tryParse(raw['valid_until'] as String)
        : null;
    final day = DateTime(today.year, today.month, today.day);
    if (until != null && until.isBefore(day)) return null;
    final url = raw['url'];
    final confidence = raw['confidence'];
    return CardNewsItem(
      id: id,
      kind: kind,
      title: title,
      body: body,
      cardIds: [
        for (final c in (raw['card_ids'] as List?) ?? const [])
          if (c is String) c,
      ],
      confidence: confidence is String ? confidence : 'reported',
      date: raw['date'] is String
          ? DateTime.tryParse(raw['date'] as String)
          : null,
      validUntil: until,
      url: url is String && url.startsWith('https://') ? url : null,
    );
  }
}

/// The items in [pack] in the order the backend listed them, skipping
/// anything malformed or past its end date. Never throws.
List<CardNewsItem> cardNewsFromPack(
  Map<String, Object?>? pack, {
  required DateTime today,
}) {
  final items = pack?['items'];
  if (items is! List) return const [];
  return [for (final raw in items) ?CardNewsItem.tryParse(raw, today)];
}
