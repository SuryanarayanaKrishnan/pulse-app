import '../../data/models.dart';

/// The first Ask Pulse prompt (#427): personalised from the person's own
/// cards when something needs attention soon, so the home is not six equal
/// generic cards. Pure and synthetic-testable: cards + now in, prompt out.
///
/// Priority: a bill due within 7 days (soonest first), then a cashback cap
/// at least 80% used but not reached (fullest first), else null and the
/// caller keeps its generic first prompt. A card with no due day set, or
/// nothing due, never invents a deadline.
({String prompt, String why})? contextualAskPrompt(
  List<CreditCard> cards,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  CreditCard? dueCard;
  var dueIn = 8; // only 0..7 days counts as "soon"
  for (final c in cards) {
    if (!c.owned || !c.hasDueDate || c.totalDue <= 0) continue;
    final d = DateTime(c.dueDate.year, c.dueDate.month, c.dueDate.day);
    final days = d.difference(today).inDays;
    if (days >= 0 && days < dueIn) {
      dueIn = days;
      dueCard = c;
    }
  }
  if (dueCard != null) {
    final when = dueIn == 0
        ? 'today'
        : dueIn == 1
        ? 'tomorrow'
        : 'in $dueIn days';
    return (
      prompt: "What's due on my ${dueCard.issuer} ${dueCard.name}?",
      why: 'Due $when',
    );
  }
  CreditCard? capCard;
  SpendCategory? capCategory;
  var capProgress = 0.8;
  for (final c in cards) {
    if (!c.owned) continue;
    for (final e in c.caps.entries) {
      final cap = e.value;
      if (cap.limit <= 0 || cap.reached) continue;
      if (cap.progress >= capProgress) {
        capProgress = cap.progress;
        capCard = c;
        capCategory = e.key;
      }
    }
  }
  if (capCard != null && capCategory != null) {
    return (
      prompt:
          'How much ${capCategory.label.toLowerCase()} cashback is left '
          'on my ${capCard.issuer} ${capCard.name}?',
      why: 'Cap nearly hit',
    );
  }
  return null;
}
