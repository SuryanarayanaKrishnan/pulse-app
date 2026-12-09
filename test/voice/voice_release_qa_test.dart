// What the release QA run of 9 Dec heard, and what it must save.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/features/voice/voice_sheet.dart';

void main() {
  test('"100 AED at Vox" heard as "advance" is VOX Cinemas, split with KP', () {
    final d = parseVoiceEntry(
      'ONE HUNDRED AED ADVANCE SPLIT WITH KP EQUALLY',
      knownPeople: const ['KP'],
    );
    expect(d.amount, 100);
    expect(d.merchant, 'VOX Cinemas');
    expect(d.categoryId, 'entertainment');
    expect(d.splitWith, ['KP']);
  });

  test('Set Al Sham goes where it was filed before', () {
    final past = voicePastCategories([
      ('SET AL SHAM', 'shopping', DateTime(2026, 11, 1)),
      ('Set Al-Sham', 'dining', DateTime(2026, 12, 1)),
      ('Carrefour', 'other', DateTime(2026, 12, 2)),
    ]);
    expect(past, {'setalsham': 'dining'});
    final d = parseVoiceEntry(
      'ONE HUNDRED AD SET AL SHAM AND',
      knownMerchants: const ['Set Al Sham'],
      rememberedCategory: (m) => past[voiceMerchantKey(m)],
    );
    expect(d.amount, 100);
    expect(d.merchant, 'Set Al Sham');
    expect(d.categoryId, 'dining');
    // A place never filed before still finds Dining from its name.
    final fresh = parseVoiceEntry('ONE HUNDRED AD SET AL SHAM AND');
    expect(fresh.categoryId, 'dining');
  });
}
