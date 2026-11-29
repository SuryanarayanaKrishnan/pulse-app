import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/providers.dart' show kvStoreProvider;
import '../core/engine/dates.dart';
import '../core/engine/fee_tracker.dart';
import '../core/utils/app_clock.dart';
import 'local/database.dart';
import 'providers.dart';

/// What the user told us about annual fees, kept on this phone: the date each
/// card's fee posts (keyed by account id), and which nudges went out.
class FeePrefsState {
  const FeePrefsState({this.feeDates = const {}, this.sent = const {}});
  final Map<String, CalDate> feeDates;
  final Set<String> sent;
}

const feePrefsKey = 'cards.fee_prefs';

class FeePrefs extends AsyncNotifier<FeePrefsState> {
  /// Fee dates live in the encrypted on-device database (so they travel with
  /// the backup and survive a new phone). Off-device (demo) they fall back to
  /// the preferences store.
  PulseDatabase? get _db => ref.read(localDatabaseProvider);

  @override
  Future<FeePrefsState> build() async {
    ref.watch(localDatabaseProvider);
    try {
      final db = _db;
      var raw = await db?.setting(feePrefsKey);
      if (raw == null) {
        // First run after the move from preferences: carry the old data over.
        raw = await ref.read(kvStoreProvider).read(feePrefsKey);
        if (raw != null && db != null) await db.putSetting(feePrefsKey, raw);
      }
      if (raw == null) return const FeePrefsState();
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final dates = <String, CalDate>{};
      for (final e in ((j['dates'] as Map?) ?? const {}).entries) {
        final d = parseDate('${e.value}');
        if (d != null) dates['${e.key}'] = d;
      }
      return FeePrefsState(
        feeDates: dates,
        sent: {for (final x in (j['sent'] as List? ?? const [])) '$x'},
      );
    } on Object {
      return const FeePrefsState();
    }
  }

  FeePrefsState get _cur => state.value ?? const FeePrefsState();

  Future<void> _save(FeePrefsState s) async {
    state = AsyncData(s);
    try {
      final raw = jsonEncode({
        'dates': {for (final e in s.feeDates.entries) e.key: e.value.toIso()},
        'sent': (s.sent.toList()..sort()).reversed.take(80).toList(),
      });
      final db = _db;
      if (db != null) {
        await db.putSetting(feePrefsKey, raw);
      } else {
        await ref.read(kvStoreProvider).write(feePrefsKey, raw);
      }
    } on Object {
      // A convenience store; the in-memory state still applies.
    }
  }

  /// Sets (or with null clears) the date this card's fee posts.
  Future<void> setFeeDate(String accountId, CalDate? date) {
    final dates = {..._cur.feeDates};
    if (date == null) {
      dates.remove(accountId);
    } else {
      dates[accountId] = date;
    }
    return _save(FeePrefsState(feeDates: dates, sent: _cur.sent));
  }

  Future<void> markSent(Iterable<String> keys) => _save(
    FeePrefsState(feeDates: _cur.feeDates, sent: {..._cur.sent, ...keys}),
  );
}

final feePrefsProvider = AsyncNotifierProvider<FeePrefs, FeePrefsState>(
  FeePrefs.new,
);

/// One card's fee standing, with the title to show.
class CardFee {
  const CardFee(this.accountId, this.title, this.outlook, {this.guess});
  final String accountId, title;
  final FeeOutlook outlook;

  /// A suggested fee date for the user to confirm; null once a date is set or
  /// when there is nothing to go on.
  final FeeDateGuess? guess;
}

/// Every owned card that has an annual fee, soonest fee first; cards without
/// a fee date come last.
final cardFeesProvider = FutureProvider<List<CardFee>>((ref) async {
  final report = await ref.watch(cardValueProvider.future);
  final prefs = await ref.watch(feePrefsProvider.future);
  final today = toDubaiDate(AppClock.now());
  final out = <CardFee>[];
  for (final x in report.extras.values) {
    final rule = x.feeRule;
    if (rule == null) continue;
    final set = prefs.feeDates[x.accountId];
    out.add(
      CardFee(
        x.accountId,
        x.title,
        feeOutlook(rule: rule, today: today, spends: x.feeSpends, feeDate: set),
        guess: set != null
            ? null
            : inferFeeDate(
                rule: rule,
                today: today,
                charges: x.feeEvidence,
                firstSeen: x.firstSeen,
              ),
      ),
    );
  }
  out.sort((a, b) {
    final da = a.outlook.daysToFee, db = b.outlook.daysToFee;
    if (da == null || db == null) {
      return da == db ? a.title.compareTo(b.title) : (da == null ? 1 : -1);
    }
    return da.compareTo(db);
  });
  return out;
});

/// The fee standing of one card, or null when it has no fee.
final cardFeeProvider = Provider.family<CardFee?, String>((ref, accountId) {
  final all = ref.watch(cardFeesProvider).value;
  if (all == null) return null;
  for (final f in all) {
    if (f.accountId == accountId) return f;
  }
  return null;
});

/// Nudges due today that were not sent before.
List<(FeeNudge, CardFee)> dueFeeNudges(List<CardFee> fees, Set<String> sent) =>
    [
      for (final f in fees)
        if (feeNudge(cardKey: f.accountId, cardTitle: f.title, o: f.outlook)
            case final n? when !sent.contains(n.key))
          (n, f),
    ];

/// Sends each due fee nudge once as a local notification. Watched by the
/// cards screen, so nudges go out whenever the app opens or the ledger changes.
final feeNotifyProvider = FutureProvider<void>((ref) async {
  final fees = await ref.watch(cardFeesProvider.future);
  final prefs = await ref.watch(feePrefsProvider.future);
  final due = dueFeeNudges(fees, prefs.sent);
  if (due.isEmpty) return;
  final reminders = ref.read(remindersProvider);
  final sent = <String>[];
  for (final (n, _) in due) {
    try {
      await reminders.schedule(
        id: 0x3000000 + (n.key.hashCode & 0xFFFFFF),
        title: n.title,
        body: n.body,
        at: DateTime.now().add(const Duration(seconds: 3)),
      );
      sent.add(n.key);
    } on Object {
      // No permission or no plugin: the in-app status still shows.
    }
  }
  if (sent.isNotEmpty) await ref.read(feePrefsProvider.notifier).markSent(sent);
});
