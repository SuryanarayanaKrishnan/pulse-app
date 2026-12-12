import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/user_edits.dart';

void main() {
  final at = DateTime.utc(2026, 3, 4, 10, 30);

  test('an edit marks the row and says which part changed', () {
    final tags = tagsAfterEdit(
      ['learned'],
      merchant: true,
      amount: false,
      date: false,
      amountMinor: 1200,
      currency: 'AED',
      postedAt: at,
    );
    expect(tags, ['learned', userEditedTag, editedMerchantTag]);
  });

  test('the captured amount and day are kept once, on the first edit', () {
    var tags = tagsAfterEdit(
      const [],
      merchant: false,
      amount: true,
      date: true,
      amountMinor: 1200,
      currency: 'AED',
      postedAt: at,
    );
    expect(tags, contains('${editOrigAmountPrefix}1200:AED'));
    expect(tags, contains('$editOrigOnPrefix${at.millisecondsSinceEpoch}'));
    // A second edit keeps what it was first captured as.
    tags = tagsAfterEdit(
      tags,
      merchant: false,
      amount: true,
      date: true,
      amountMinor: 1500,
      currency: 'AED',
      postedAt: at.add(const Duration(days: 2)),
    );
    expect(tags.where((t) => t.startsWith(editOrigAmountPrefix)), [
      '${editOrigAmountPrefix}1200:AED',
    ]);
    expect(tags.where((t) => t.startsWith(editOrigOnPrefix)).length, 1);
    expect(tags.where((t) => t == userEditedTag).length, 1);
  });

  test('a new amount drops the converted-currency tags', () {
    final tags = tagsAfterEdit(
      ['aed_billed:9300', 'fx:GBP:2000:exact', 'learned'],
      merchant: false,
      amount: true,
      date: false,
      amountMinor: 2000,
      currency: 'GBP',
      postedAt: at,
    );
    expect(tags.any((t) => t.startsWith('aed_billed:')), isFalse);
    expect(tags.any((t) => t.startsWith('fx:')), isFalse);
    expect(tags, contains('${editOrigAmountPrefix}2000:GBP'));
    expect(tags, contains('learned'));
  });

  test('nothing changed: no mark', () {
    final tags = tagsAfterEdit(
      ['aed_billed:9300'],
      merchant: false,
      amount: false,
      date: false,
      amountMinor: 1,
      currency: 'AED',
      postedAt: at,
    );
    expect(tags, ['aed_billed:9300']);
  });

  test('moving to another day keeps the time of day', () {
    final original = DateTime(2026, 3, 4, 18, 45, 12);
    final moved = onDay(original, DateTime(2026, 2, 27));
    expect(moved, DateTime(2026, 2, 27, 18, 45, 12));
  });
}
