/// Fixes the user made by hand to a captured payment. Detection is a draft:
/// once the user has changed a payment's name, amount or day, that is the
/// truth, and the tags below say so to everything that reads the row later
/// (a second alert for the same purchase, a statement line, sync).
///
/// Pure: works on a row's tag list, no I/O.
library;

/// On a payment the user edited by hand (name, amount or day).
const userEditedTag = 'user_edited';

/// Which part was edited, next to [userEditedTag].
const editedMerchantTag = 'edited_merchant';
const editedAmountTag = 'edited_amount';
const editedDateTag = 'edited_date';

/// On a payment whose category the user picked by hand. Separate from
/// [userEditedTag] (name, amount or day) so each detail can say whose it is.
const editedCategoryTag = 'edited_category';

/// [tags] with [editedCategoryTag] on when [byYou], off otherwise.
List<String> tagsWithCategoryByYou(List<String> tags, {required bool byYou}) {
  final out = [
    for (final t in tags)
      if (t != editedCategoryTag) t,
  ];
  if (byYou) out.add(editedCategoryTag);
  return out;
}

/// What the payment was captured as, kept the first time it is edited, so a
/// later alert or statement line for the same purchase can still be matched
/// to it: `edit_orig_amount:<minor>:<currency>` and
/// `edit_orig_on:<epoch ms, UTC>`.
const editOrigAmountPrefix = 'edit_orig_amount:';
const editOrigOnPrefix = 'edit_orig_on:';

/// Tags carrying a converted amount, which no longer apply once the user has
/// typed the amount in AED.
const _fxPrefixes = ['aed_billed:', 'fx:'];

/// [tags] after an edit. [amountMinor]/[currency]/[postedAt] are the values
/// before the edit; the original ones are kept only the first time.
List<String> tagsAfterEdit(
  List<String> tags, {
  required bool merchant,
  required bool amount,
  required bool date,
  required int amountMinor,
  required String currency,
  required DateTime postedAt,
}) {
  final out = [
    for (final t in tags)
      if (!(amount && _fxPrefixes.any(t.startsWith))) t,
  ];
  void add(String t) {
    if (!out.contains(t)) out.add(t);
  }

  if (!merchant && !amount && !date) return out;
  add(userEditedTag);
  if (merchant) add(editedMerchantTag);
  if (amount) {
    add(editedAmountTag);
    if (!out.any((t) => t.startsWith(editOrigAmountPrefix))) {
      out.add('$editOrigAmountPrefix$amountMinor:$currency');
    }
  }
  if (date) {
    add(editedDateTag);
    if (!out.any((t) => t.startsWith(editOrigOnPrefix))) {
      out.add('$editOrigOnPrefix${postedAt.toUtc().millisecondsSinceEpoch}');
    }
  }
  return out;
}

/// [original]'s time of day on [day]'s calendar date (both local), so moving a
/// payment to another day keeps when in the day it happened.
DateTime onDay(DateTime original, DateTime day) {
  final o = original.toLocal();
  return DateTime(
    day.year,
    day.month,
    day.day,
    o.hour,
    o.minute,
    o.second,
    o.millisecond,
  );
}
