import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/capture_source.dart';
import '../../capture/kv_store.dart';
import '../../capture/providers.dart';
import '../../core/engine/pay_cycle.dart';
import '../../core/currency/home_currency.dart';
import '../../core/engine/country_support.dart';
import '../../data/home_currency_providers.dart';
import '../../data/local/card_cycles.dart' show catalogCurrency;
import '../../data/providers.dart';
import '../capture/capture_guide_screen.dart' show guideDoneKey;

/// The basics that make Pulse usable, history first (#426): past months from
/// Gmail or a statement give an instant result (Everything found, with
/// logos and categories) before any form-filling; cards next (confirm what
/// history found), then salary and the budget drafted from it, then the
/// from-now capture automations, voice last.
/// Each one is done when the thing it sets up exists (a salary, a budget, a
/// card), not when a screen was visited, so the list is always true and
/// picks up where the person left off, even after a reinstall.
enum SetupStep {
  /// Salary, the day it last came in and the money in the bank now: what
  /// "left to spend" and the budget month count from (surya, 2026-12-08).
  salary,

  /// Build my budget: categories with an amount each, from the salary.
  budget,

  /// iPhone: the Wallet automation that logs every tap-to-pay.
  walletTaps,

  /// iPhone: the Message automation. Android: SMS and notification access.
  bankTexts,

  /// Say a payment out loud once, so the fastest way to log is known.
  voice,

  /// The cards the person holds, for "which card" and cashback caps.
  cards,

  /// A statement or Gmail, to fill the months before Pulse. Optional.
  history,
}

extension SetupStepText on SetupStep {
  String get title => switch (this) {
    SetupStep.voice => 'Log a payment by voice',
    SetupStep.walletTaps => 'Apple Pay taps',
    SetupStep.bankTexts => 'Bank texts',
    SetupStep.salary => 'Your salary and payday',
    SetupStep.budget => 'Your budget and categories',
    SetupStep.cards => 'Your cards',
    SetupStep.history => 'See your last month',
  };

  String get why => switch (this) {
    SetupStep.voice => 'Say "50 at Carrefour" and it is saved. 30 seconds.',
    SetupStep.walletTaps =>
      'Tap-to-pay logs itself from now on. About 1 minute.',
    // iPhone automations only see texts from now on; Android reads the
    // last 90 days of bank texts once (add_bank_sheet.dart).
    SetupStep.bankTexts =>
      defaultTargetPlatform == TargetPlatform.iOS
          ? 'New bank alerts log themselves from now on. About 1 minute.'
          : 'Bank alerts log themselves, and the last 90 days come in once. '
                'About 1 minute.',
    SetupStep.salary => 'So left to spend is right from today. 30 seconds.',
    SetupStep.budget => 'A full month drafted from your salary. 1 minute.',
    SetupStep.cards => 'Tap the cards you hold. Pulse picks the best one.',
    SetupStep.history =>
      'See last month from Gmail or a statement, sorted for you.',
  };

  String get skipKey => name;

  IconData get icon => switch (this) {
    SetupStep.voice => Icons.mic_rounded,
    SetupStep.walletTaps => Icons.contactless_rounded,
    SetupStep.bankTexts => Icons.sms_rounded,
    SetupStep.salary => Icons.payments_outlined,
    SetupStep.budget => Icons.pie_chart_outline_rounded,
    SetupStep.cards => Icons.credit_card_rounded,
    SetupStep.history => Icons.upload_file_rounded,
  };
}

enum SetupState {
  todo,
  done,
  skipped,

  /// The person did their part (access is on, the automation is made), but
  /// nothing has come through yet. Never shown as done, and never asked for
  /// again on Home either: there is nothing left for them to do.
  waiting,
}

class SetupItem {
  const SetupItem(this.step, this.state, {this.note});
  final SetupStep step;
  final SetupState state;

  /// What the list says in place of the step's own line: what it waits for,
  /// or what Pulse cannot read in this country yet.
  final String? note;
  bool get handled => state != SetupState.todo;
}

class SetupProgress {
  const SetupProgress(this.items);
  final List<SetupItem> items;

  int get doneCount => items.where((i) => i.state == SetupState.done).length;
  int get handledCount => items.where((i) => i.handled).length;
  int get total => items.length;

  /// Every step is done, was skipped or only waits: Home stops showing the
  /// setup card.
  bool get complete => items.every((i) => i.handled);

  /// The first step not yet done or skipped.
  SetupItem? get next => items.where((i) => !i.handled).firstOrNull;

  SetupState stateOf(SetupStep s) =>
      items.where((i) => i.step == s).firstOrNull?.state ?? SetupState.done;
}

/// Steps skipped with "Skip this step", comma separated. Copied into backups
/// (kv_mirror) so a new phone does not ask again.
const setupSkippedKey = 'setup.skipped';

/// Set once a payment was saved by voice from setup or anywhere else.
const setupVoiceKey = 'setup.voice_done';

/// The steps for this phone. iPhone has two capture automations; Android has
/// one permission sheet that covers texts and wallet notifications.
List<SetupStep> setupStepsFor({required bool iphone}) => [
  // Value first: connect history so Pulse can show found money before
  // asking the person to type salary/budget answers it may already know.
  SetupStep.history,
  SetupStep.cards,
  SetupStep.salary,
  SetupStep.budget,
  if (iphone) SetupStep.walletTaps,
  SetupStep.bankTexts,
  SetupStep.voice,
];

/// Pure: a step's state from what exists. Kept apart for unit tests.
SetupState setupStateOf(
  SetupStep step, {
  required Set<SetupStep> done,
  required Set<String> skipped,
  Set<SetupStep> waiting = const {},
}) {
  if (done.contains(step)) return SetupState.done;
  if (waiting.contains(step)) return SetupState.waiting;
  if (skipped.contains(step.skipKey)) return SetupState.skipped;
  return SetupState.todo;
}

/// Pure: what "Bank texts" says while no text was read. A text that came in
/// and could not be read is named by its sender.
String bankTextsWaitingLine({
  required bool iphone,
  required bool textsOn,
  required bool unread,
  String? unreadSender,
}) {
  if (unread) {
    return unreadSender == null
        ? 'A bank text came in, but Pulse could not read it.'
        : 'A text from $unreadSender came in, but Pulse could not read it.';
  }
  if (!textsOn) return 'Wallet alerts are on. Bank texts are still off.';
  return iphone
      ? 'Set up. No bank text read yet: this is done when the first one is.'
      : 'Allowed. No bank text read yet: this is done when the first one is.';
}

/// Pure: the line under a step when Pulse knows no bank or card there yet.
/// Null leaves the step's own line.
String? unsupportedNote(SetupStep step, CountrySupport india) => switch (step) {
  SetupStep.bankTexts when !india.readsTexts =>
    "Pulse does not read any Indian bank's texts yet. Skip this for now.",
  SetupStep.history when !india.readsTexts =>
    'No Indian bank is known yet, so its emails and statements may '
        'not read. You can start fresh.',
  SetupStep.cards when india.cards == 0 =>
    'No Indian card is on the list yet. Skip this if yours are Indian.',
  _ => null,
};

/// The billing currency of every card in the catalog, null when there is no
/// catalog on this phone. A card that states none is a UAE one.
final catalogCurrenciesProvider = FutureProvider<List<String>?>((ref) async {
  final db = ref.watch(localDatabaseProvider);
  if (db == null) return null;
  // The bundled list is loaded once the catalog is first read.
  await ref.watch(catalogProvider.future);
  return [
    for (final c in await db.select(db.catalogCards).get())
      catalogCurrency(c) ?? 'AED',
  ];
});

Set<String> _parseSkipped(String? raw) => {
  for (final s in (raw ?? '').split(','))
    if (s.trim().isNotEmpty) s.trim(),
};

final setupProgressProvider = FutureProvider.autoDispose<SetupProgress>((
  ref,
) async {
  final iphone = ref.watch(iosCaptureProvider);
  final kv = ref.watch(kvStoreProvider);
  final steps = setupStepsFor(iphone: iphone);
  final done = <SetupStep>{};
  final waiting = <SetupStep>{};
  final notes = <SetupStep, String>{};

  Future<T?> safe<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on Object {
      return null;
    }
  }

  if (await safe(() => kv.read(setupVoiceKey)) == '1') {
    done.add(SetupStep.voice);
  }
  final svc = ref.watch(captureServiceProvider);
  Future<bool> guided(CaptureSource s) async =>
      (await safe(() => kv.read(guideDoneKey(s)))) != null ||
      (await safe(() => svc.sourceFirstSeen(s))) != null;
  if (iphone) {
    if (await guided(CaptureSource.wallet)) done.add(SetupStep.walletTaps);
  }
  // "Bank texts" is done when a bank text was read, not when access was
  // given (#725). Access with nothing read yet waits, and says so.
  final st = iphone ? null : await safe(svc.status);
  final set = iphone
      ? await guided(CaptureSource.bankSms)
      : st?.anyCapture ?? false;
  final pipeline = ref.watch(ingestPipelineProvider);
  // A payment that just came in may be that first text.
  await safe(() => ref.watch(transactionsProvider.future));
  if (await safe(() async => await pipeline?.hasReadBankText() ?? false) ??
      false) {
    done.add(SetupStep.bankTexts);
  } else {
    final unread = await safe(() async => await pipeline?.newestUnreadText());
    final came = unread?.waiting ?? false;
    if (set || came) {
      waiting.add(SetupStep.bankTexts);
      notes[SetupStep.bankTexts] = bankTextsWaitingLine(
        iphone: iphone,
        textsOn: iphone || (st?.smsReceive ?? false),
        unread: came,
        unreadSender: unread?.sender,
      );
    }
  }
  final salary = await safe(() => ref.watch(manualSalaryProvider.future));
  final cycle = await safe(() => ref.watch(payCycleProvider.future));
  if (salary != null || cycle?.source == PayCycleSource.detected) {
    done.add(SetupStep.salary);
  }
  final plan = await safe(() => ref.watch(currentFlexPlanProvider.future));
  if ((plan?.plannedMinor ?? 0) > 0) done.add(SetupStep.budget);
  final cards = await safe(() => ref.watch(myCardsProvider.future));
  if (cards != null && cards.isNotEmpty) done.add(SetupStep.cards);
  final statements = await safe(() => ref.watch(statementsProvider.future));
  final mail = await safe(() => ref.watch(emailConnectionsProvider.future));
  if ((statements?.isNotEmpty ?? false) || (mail?.isNotEmpty ?? false)) {
    done.add(SetupStep.history);
  }

  final skipped = _parseSkipped(
    await safe<String?>(() => kv.read(setupSkippedKey)),
  );
  if (ref.watch(homeCurrencyProvider) == HomeCurrency.inr) {
    List<String>? currencies;
    try {
      currencies = await ref.watch(catalogCurrenciesProvider.future);
    } on Object {
      // No card list to read: nothing is said about cards.
    }
    final india = countrySupport(indiaCode, cardCurrencies: currencies);
    for (final s in steps) {
      final n = unsupportedNote(s, india);
      if (n != null) notes.putIfAbsent(s, () => n);
    }
  }
  return SetupProgress([
    for (final s in steps)
      SetupItem(
        s,
        setupStateOf(s, done: done, skipped: skipped, waiting: waiting),
        note: notes[s],
      ),
  ]);
});

/// "Skip this step": remembered, and the step can still be done any time.
Future<void> skipSetupStep(WidgetRef ref, SetupStep step) async {
  final kv = ref.read(kvStoreProvider);
  try {
    final now = _parseSkipped(await kv.read(setupSkippedKey))
      ..add(step.skipKey);
    await kv.write(setupSkippedKey, now.join(','));
  } on Object {
    // Storage unreadable: the step just stays on the list.
  }
  ref.invalidate(setupProgressProvider);
}

/// Called when a payment was saved by voice: the voice step is done.
Future<void> markVoiceUsed(KvStore kv) async {
  try {
    await kv.write(setupVoiceKey, '1');
  } on Object {
    // Not worth failing a saved payment over.
  }
}
