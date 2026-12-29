import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/source/payment_source.dart' show sourceBankName;
import '../../core/analytics/analytics.dart';
import '../../core/ai/assistant_routes.dart';
import '../../core/engine/split_settle.dart' show Counterparty;
import '../../core/engine/types.dart' show Direction;
import '../../core/engine/voice_command.dart';
import '../../core/engine/voice_entry.dart';
import '../../core/router/router.dart' show Routes, rootNavigatorKey;
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/card_util.dart' show rankCardsFor;
import '../../data/home_currency_providers.dart' show homeMoneyProvider;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart' show cashAccountKey;
import '../../capture/providers.dart' show kvStoreProvider;
import '../assistant/assistant_sheet.dart' show openAppRoute, showAssistant;
import '../cards/mark_paid_sheet.dart' show showMarkPaid;
import '../categories/category_picker.dart';
import '../demo/demo_mode.dart' show DemoAction, demoTakesOver;
import '../transactions/payment_currency.dart'
    show convertPaid, isTypedCurrency;
import '../onboarding/setup_steps.dart'
    show markVoiceUsed, setupProgressProvider;
import '../splits/auto_settle.dart' show autoSettleServiceProvider;
import '../tour/intro/intro_marks.dart';
import '../transactions/paid_with.dart' show cardLabel, pickPaidWith;
import '../transactions/tx_detail_sheet.dart';
import 'offline_voice_recognizer.dart';
import 'voice_actions.dart';
import 'voice_ask.dart';
import 'voice_context.dart';
import 'voice_language_providers.dart';
import 'voice_language_section.dart';
import 'voice_logger.dart';
import 'voice_recognizer.dart';
import 'voice_stages.dart';
import 'voice_understanding.dart';

export 'voice_context.dart' show voiceMerchantKey, voicePastCategories;

/// Opens voice over whatever is on screen: it starts listening at once, does
/// what was said (a payment, a fix, a transfer, a question...), shows what
/// happened with an Undo, and closes by itself.
///
/// [listen] false opens it ready, with the microphone off until the person
/// taps it (a `pulse://voice` link). Asking to listen while a ready sheet is
/// already open starts it.
Future<void> showVoiceLog([BuildContext? context, bool listen = true]) async {
  if (_open) {
    if (listen) {
      final current = _current;
      if (current != null) {
        current._startFromReady();
      } else {
        // The sheet is on its way up and has not built yet.
        _listenWhenOpen = true;
      }
    }
    return;
  }
  final ctx = context ?? rootNavigatorKey.currentContext;
  if (ctx == null) return;
  // In the demo household a payment is not logged: "Make it yours" instead,
  // as Add does.
  if (demoTakesOver(ctx, DemoAction.addPayment)) return;
  _open = true;
  try {
    await showPulseSheet<void>(
      ctx,
      builder: (_) => VoiceLogSheet(listen: listen),
    );
  } finally {
    _open = false;
    _listenWhenOpen = false;
  }
}

/// One voice sheet at a time, however many doors asked (a double tap, the
/// app icon shortcut arriving while the button was tapped).
bool _open = false;

/// The open sheet, so a later door that listens can start a ready one.
_VoiceLogSheetState? _current;

/// A door that listens arrived while a ready sheet was still opening.
bool _listenWhenOpen = false;

enum _Stage {
  /// Opened by a link: the microphone is off until the person taps.
  ready,
  listening,

  /// Working out what was meant, or doing it.
  working,
  saving,
  saved,
  check,
  problem,
  askCard,

  /// One short question (#719).
  clarify,
  done,
  confirm,
  answer,

  /// Nothing was done, and why.
  note,
}

class VoiceLogSheet extends ConsumerStatefulWidget {
  const VoiceLogSheet({
    super.key,
    this.autoClose = const Duration(seconds: 3),
    this.listen = true,
  });

  /// False: open ready, and start listening only when the person taps.
  final bool listen;

  /// How long "Recorded" stays before the sheet closes by itself. Any touch
  /// on the sheet keeps it open.
  final Duration autoClose;

  @override
  ConsumerState<VoiceLogSheet> createState() => _VoiceLogSheetState();
}

class _VoiceLogSheetState extends ConsumerState<VoiceLogSheet> {
  late _Stage _stage = widget.listen ? _Stage.listening : _Stage.ready;
  String _words = '';
  VoiceDraft? _draft;
  VoiceSaved? _saved;

  /// "50 at Carrefour and 30 at VOX": the payments still to save, in order.
  final List<VoiceDraft> _queue = [];

  /// The payments already saved from this sentence, before [_saved].
  final List<VoiceSaved> _batch = [];
  VoiceProblem? _problem;
  Timer? _closeTimer;
  late final VoiceRecognizer _mic;
  late final ProviderContainer _container;
  late final VoiceUnderstanding _understanding;
  late final Future<void> _ready;
  VoiceWorld _world = const VoiceWorld();

  /// What was said, as understood so far. While [_Stage.clarify] (or a card
  /// question that was asked for) is up, the one waiting for its answer.
  VoiceCommand? _command;

  /// The payments to choose from, when the question is which one.
  List<Transaction> _payments = const [];

  /// The payment that was chosen.
  Transaction? _target;

  /// One question for a sentence, no more.
  bool _asked = false;

  /// Listening for the answer to the question on screen.
  bool _hearing = false;
  String _answerWords = '';

  VoiceDone? _done;
  VoiceConfirm? _confirm;
  VoiceAnswer? _answer;
  String _note = '';
  bool _showExamples = false;

  List<CreditCard> get _cards => _world.cards;
  VoiceContext get _ctx => _world.context;
  VoiceSession get _session => _container.read(voiceSessionProvider);
  VoiceAsking get _asking => VoiceAsking(_container);
  VoiceActions get _actions => VoiceActions(
    repo: _container.read(repositoryProvider),
    session: _session,
    context: _ctx,
    cards: _cards,
    bookRate: _world.bookRate,
  );

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _understanding = _container.read(voiceUnderstandingProvider);
    _ready = _understanding.ready().catchError((Object _) {});
    _mic = VoiceEndpointer(
      _container.read(voiceRecognizerProvider),
      // An answer to a question is a word or two: any words are enough.
      isComplete: (t) =>
          _stage != _Stage.listening ||
          voiceSentenceComplete(t, knownPeople: _ctx.people),
    );
    _current = this;
    final listen = widget.listen || _listenWhenOpen;
    _listenWhenOpen = false;
    if (listen) {
      _stage = _Stage.listening;
      _begin();
    }
  }

  /// Starts listening when the sheet is still waiting for the person.
  void _startFromReady() {
    if (mounted && _stage == _Stage.ready) _begin();
  }

  /// The first listen of this sheet, always asked for by the person.
  void _begin() {
    unawaited(_listen());
    // Hindi and Hinglish: fetched the first time voice is used on Wi-Fi.
    unawaited(_container.read(voiceLanguageProvider.notifier).autoStart());
  }

  @override
  void dispose() {
    // Closed by any route (a test tearing down, a link replacing it): the
    // next door must be able to open it again.
    _open = false;
    if (identical(_current, this)) _current = null;
    _closeTimer?.cancel();
    if (_stage == _Stage.listening || _hearing) unawaited(_mic.cancel());
    super.dispose();
  }

  // ---- hearing ---------------------------------------------------------------

  Future<void> _listen() async {
    if (_hearing) unawaited(_mic.cancel());
    setState(() {
      _stage = _Stage.listening;
      _words = '';
      _draft = null;
      _saved = null;
      _problem = null;
      _queue.clear();
      _batch.clear();
      _command = null;
      _payments = const [];
      _target = null;
      _asked = false;
      _hearing = false;
      _answerWords = '';
      _done = null;
      _confirm = null;
      _answer = null;
    });
    _world = await loadVoiceWorld(_container);
    if (!mounted || _stage != _Stage.listening) return;
    await _mic.listen(
      hints: _world.hints,
      onHeard: _onHeard,
      onProblem: (p) {
        if (!mounted || _stage != _Stage.listening) return;
        setState(() {
          _stage = _Stage.problem;
          _problem = p;
        });
      },
    );
  }

  void _onHeard(Heard h) {
    if (!mounted || _stage != _Stage.listening) return;
    setState(() => _words = h.text);
    if (!h.isFinal) return;
    final readings = [
      if (h.text.trim().isNotEmpty) h.text,
      for (final a in h.alternatives)
        if (a.trim().isNotEmpty) a,
    ];
    if (readings.isEmpty) {
      setState(() {
        _stage = _Stage.problem;
        _problem = VoiceProblem.silence;
      });
      return;
    }
    unawaited(
      _work(() async {
        // Loading takes a moment the first time; never wait long for it.
        await _ready.timeout(const Duration(seconds: 3), onTimeout: () {});
        await _handle(_understanding.bestVoiceReading(readings, _ctx));
      }),
    );
  }

  /// Runs [f] with "One moment…" up; a failure shows as one, with nothing
  /// left half shown.
  Future<void> _work(Future<void> Function() f) async {
    _stopHearing();
    setState(() => _stage = _Stage.working);
    try {
      await f();
    } on Object catch (e) {
      // Only the kind of failure: never the words.
      debugPrint('Voice command failed: ${e.runtimeType}');
      if (!mounted) return;
      setState(() {
        _stage = _Stage.problem;
        _problem = VoiceProblem.failed;
      });
    }
  }

  void _stopHearing() {
    if (!_hearing) return;
    _hearing = false;
    unawaited(_mic.cancel());
  }

  /// Listens for the answer to the question on screen. Not hearing one is no
  /// problem: the choices stay there to tap.
  Future<void> _hearAnswer() async {
    setState(() {
      _hearing = true;
      _answerWords = '';
    });
    await _mic.listen(
      hints: _world.hints,
      onHeard: (h) {
        if (!mounted || !_hearing) return;
        setState(() => _answerWords = h.text);
        if (!h.isFinal) return;
        final said = [
          if (h.text.trim().isNotEmpty) h.text,
          for (final a in h.alternatives)
            if (a.trim().isNotEmpty) a,
        ];
        setState(() => _hearing = false);
        if (said.isNotEmpty) _answered(said);
      },
      onProblem: (_) {
        if (mounted && _hearing) setState(() => _hearing = false);
      },
    );
  }

  // ---- doing it --------------------------------------------------------------

  Future<void> _handle(VoiceCommand cmd) async {
    if (!mounted) return;
    _command = cmd;
    if (cmd.intent == VoiceIntent.cancel) return _close();
    final ask = cmd.ask;
    if (ask != null) {
      final first = cmd.drafts.firstOrNull;
      if (cmd.intent == VoiceIntent.log &&
          ask == VoiceAsk.card &&
          first != null &&
          first.ready &&
          _cards.isNotEmpty) {
        // The card question has a look of its own, best card first.
        _take(_queued(cmd.drafts));
        if (_stage == _Stage.askCard && !_asked) {
          _asked = true;
          unawaited(_hearAnswer());
        }
        return;
      }
      if (_asked) return _finishByHand(cmd);
      if (ask == VoiceAsk.target)
        return _show(await _actions.whichPayment(cmd));
      return _clarify(cmd);
    }
    switch (cmd.intent) {
      case VoiceIntent.log:
        _take(
          _queued(
            cmd.drafts.isNotEmpty
                ? cmd.drafts
                : [
                    VoiceDraft(
                      transcript: cmd.transcript,
                      amount: cmd.amount,
                      currency: cmd.currency ?? _ctx.homeCurrency,
                      homeCurrency: _ctx.homeCurrency,
                    ),
                  ],
          ),
        );
      case VoiceIntent.none || VoiceIntent.cancel:
        _nothing();
      case VoiceIntent.open:
        await _go(cmd.screen);
      case VoiceIntent.ask:
        await _show(await _asking.answer(cmd.transcript));
      case VoiceIntent.appChange:
        await _show(await _asking.change(cmd));
      case VoiceIntent.settle ||
          VoiceIntent.transfer ||
          VoiceIntent.payCardBill ||
          VoiceIntent.splitLast ||
          VoiceIntent.correctLast ||
          VoiceIntent.deleteLast:
        await _show(
          await _actions.carryOut(cmd, target: _target, asked: _asked),
        );
    }
  }

  Future<void> _show(VoiceOutcome out) async {
    if (out is VoiceDone) _refresh();
    if (!mounted) return;
    switch (out) {
      case VoiceDone():
        HapticFeedback.mediumImpact();
        setState(() {
          _done = out;
          _stage = _Stage.done;
        });
        _closeSoon();
      case VoiceNeeds(:final command, :final payments):
        if (_asked) return _finishByHand(command);
        _clarify(command, payments: payments);
      case VoiceNotDone(:final why):
        setState(() {
          _note = why;
          _showExamples = false;
          _stage = _Stage.note;
        });
      case VoiceConfirm():
        setState(() {
          _confirm = out;
          _stage = _Stage.confirm;
        });
      case VoiceAnswer():
        setState(() {
          _answer = out;
          _stage = _Stage.answer;
        });
      case VoiceOpens(:final screen):
        await _go(screen);
      case VoiceHandOver(:final question):
        await _leave((root) => showAssistant(root, question: question));
    }
  }

  /// Everything the change could show on.
  void _refresh() {
    invalidateWalletIn(_container);
    invalidateGoalsIn(_container);
  }

  void _nothing() => setState(() {
    _note = 'I didn’t catch something to do';
    _showExamples = true;
    _stage = _Stage.note;
  });

  void _close() {
    if (mounted) Navigator.of(context).maybePop();
  }

  /// Closed first, then [open]: a pop still under way would otherwise take
  /// the new sheet or screen down instead.
  Future<void> _leave(void Function(BuildContext root) open) async {
    if (!mounted) return;
    final root = rootNavigatorKey.currentContext ?? context;
    await Navigator.of(context).maybePop();
    if (root.mounted) open(root);
  }

  Future<void> _go(String? screen) async {
    final route = screen == null ? null : routeForScreen(screen);
    if (route == null) return _nothing();
    await _leave((root) => openAppRoute(root, route));
  }

  /// "Recorded" goes away by itself; a fix or a move, with more to read,
  /// stays twice as long.
  void _closeSoon() {
    _closeTimer?.cancel();
    _closeTimer = Timer(
      _stage == _Stage.done ? widget.autoClose * 2 : widget.autoClose,
      _close,
    );
  }

  // ---- the one question ------------------------------------------------------

  void _clarify(VoiceCommand cmd, {List<Transaction> payments = const []}) {
    _command = cmd;
    _payments = payments;
    if (cmd.ask != VoiceAsk.intent &&
        cmd.ask != VoiceAsk.amount &&
        cmd.ask != VoiceAsk.merchant &&
        _choices(cmd).isEmpty &&
        cmd.ask != VoiceAsk.person) {
      // No account or card to choose from: the question has no answer.
      unawaited(_finishByHand(cmd));
      return;
    }
    _asked = true;
    setState(() => _stage = _Stage.clarify);
    unawaited(_hearAnswer());
  }

  String _question(VoiceCommand cmd) => switch (cmd.ask!) {
    VoiceAsk.intent => 'What should I do with that?',
    VoiceAsk.amount => 'How much?',
    VoiceAsk.person =>
      cmd.intent == VoiceIntent.settle ? 'Who was it?' : 'Split with whom?',
    VoiceAsk.account =>
      cmd.fromAccountId == null ? 'From which account?' : 'To which account?',
    VoiceAsk.card => 'Which card?',
    VoiceAsk.target => 'Which payment?',
    VoiceAsk.merchant => 'Where was it?',
  };

  static const _intentLabels = <VoiceIntent, String>{
    VoiceIntent.log: 'Record a payment',
    VoiceIntent.settle: 'Settle up with someone',
    VoiceIntent.transfer: 'Move my own money',
    VoiceIntent.payCardBill: 'Mark a card bill paid',
    VoiceIntent.splitLast: 'Split the last payment',
    VoiceIntent.correctLast: 'Change the last payment',
    VoiceIntent.deleteLast: 'Remove the last payment',
    VoiceIntent.ask: 'Answer a question',
    VoiceIntent.open: 'Open a screen',
    VoiceIntent.appChange: 'Set a budget or goal',
  };

  List<VoiceChoice> _choices(VoiceCommand cmd) {
    VoiceChoice words(String w) => VoiceChoice(
      id: w,
      label: w,
      onTap: () => _tapped(_understanding.answerVoiceAsk(cmd, w, _ctx)),
    );
    switch (cmd.ask!) {
      case VoiceAsk.intent:
        return [
          for (final i in cmd.maybe)
            if (_intentLabels[i] != null)
              VoiceChoice(
                id: i.name,
                label: _intentLabels[i]!,
                onTap: () => _tappedIntent(cmd, i),
              ),
        ];
      case VoiceAsk.account:
        final known = {cmd.fromAccountId, cmd.toAccountId};
        return [
          for (final a in _ctx.accounts)
            if (cmd.options.isEmpty
                ? !known.contains(a.id)
                : cmd.options.contains(a.id) || cmd.options.contains(a.name))
              VoiceChoice(
                id: a.id,
                label: a.name,
                onTap: () => _tapped(cmd.withAccount(a.id)),
              ),
        ];
      case VoiceAsk.card:
        return [
          for (final c in _cards)
            if (cmd.options.isEmpty || cmd.options.contains(c.id))
              VoiceChoice(
                id: c.id,
                label: cardLabel(c),
                onTap: () => _tapped(cmd.withCard(c.id)),
              ),
        ];
      case VoiceAsk.person:
        final mine =
            cmd.intent == VoiceIntent.settle ||
            cmd.intent == VoiceIntent.splitLast;
        return [
          for (final p
              in cmd.options.isEmpty ? _ctx.people.take(4) : cmd.options)
            mine
                ? VoiceChoice(
                    id: p,
                    label: p,
                    onTap: () => _tapped(cmd.withPerson(p)),
                  )
                : words(p),
        ];
      case VoiceAsk.target:
        return [
          for (final t in _payments)
            VoiceChoice(
              id: t.id,
              label: t.merchant,
              detail: Money.fmt(t.shownAmount, t.shownCurrency),
              onTap: () => _tappedPayment(cmd, t),
            ),
        ];
      case VoiceAsk.amount || VoiceAsk.merchant:
        return [for (final o in cmd.options) words(o)];
    }
  }

  void _tapped(VoiceCommand cmd) => unawaited(_work(() => _handle(cmd)));

  void _tappedPayment(VoiceCommand cmd, Transaction t) {
    _target = t;
    _tapped(cmd.asking(null));
  }

  void _tappedIntent(VoiceCommand cmd, VoiceIntent meant) {
    var next = _understanding.answerVoiceAsk(
      cmd,
      voiceIntentAnswers[meant]!,
      _ctx,
    );
    // The tap decides: whatever was made of the words, only that is done.
    if (next.intent != meant) next = cmd.meaning(meant);
    _tapped(
      meant == VoiceIntent.ask
          ? VoiceCommand(intent: meant, transcript: cmd.transcript)
          : next,
    );
  }

  /// What was said back.
  void _answered(List<String> readings) {
    final cmd = _command!;
    if (cmd.ask == VoiceAsk.target) {
      final hit = _paymentSaid(readings);
      if (hit != null) return _tappedPayment(cmd, hit);
    }
    VoiceCommand? next;
    for (final r in readings) {
      final c = _understanding.answerVoiceAsk(cmd, r, _ctx);
      next ??= c;
      if (c.ask == null) {
        next = c;
        break;
      }
    }
    final open = next!.ask != null;
    // Choices are still there to tap, so a mishear costs nothing.
    if (open && (_stage == _Stage.askCard || cmd.ask == VoiceAsk.target)) {
      return;
    }
    _tapped(next);
  }

  /// The one listed payment the words name, by its shop or its amount.
  Transaction? _paymentSaid(List<String> readings) {
    for (final r in readings) {
      final low = r.toLowerCase();
      final said = low.split(RegExp(r'[^a-z0-9.]+')).toSet();
      final hits = [
        for (final t in _payments)
          if (t.merchant
                  .toLowerCase()
                  .split(RegExp(r'[^a-z0-9]+'))
                  .any((w) => w.length > 2 && said.contains(w)) ||
              said.contains(t.amount.toStringAsFixed(0)))
            t,
      ];
      if (hits.length == 1) return hits.single;
    }
    return null;
  }

  /// Asked once already, or nothing to choose from: the right form opens
  /// with what is known, so nothing said is lost.
  Future<void> _finishByHand(VoiceCommand cmd) async {
    switch (cmd.intent) {
      case VoiceIntent.transfer:
        await _leave(
          (root) => showPulseSheet<void>(
            root,
            builder: (_) => AddManualTxSheet(
              initialAmount: cmd.amount,
              initialMerchant: 'Transfer',
              // Never spending, whatever else is left as it is.
              initialCategory: voiceTransferCategory,
              initialPaidWith: cmd.fromAccountId ?? cashAccountKey,
            ),
          ),
        );
      case VoiceIntent.payCardBill:
        final card = _cards.where((c) => c.id == cmd.cardId).firstOrNull;
        await _leave(
          (root) => card == null
              ? openAppRoute(root, Routes.cards)
              : showMarkPaid(root, card),
        );
      case VoiceIntent.settle:
        await _leave((root) => openAppRoute(root, Routes.splits));
      case VoiceIntent.splitLast ||
          VoiceIntent.correctLast ||
          VoiceIntent.deleteLast:
        final txs = await _container.read(repositoryProvider).transactions();
        final tx = _target ?? _session.lastPayment(txs);
        await _leave(
          (root) => tx == null
              ? openAppRoute(root, Routes.activity)
              : showPulseSheet<void>(
                  root,
                  builder: (_) => TxDetailSheet(tx: tx),
                ),
        );
      case VoiceIntent.ask || VoiceIntent.appChange:
        await _leave((root) => showAssistant(root, question: cmd.transcript));
      case VoiceIntent.log ||
          VoiceIntent.open ||
          VoiceIntent.cancel ||
          VoiceIntent.none:
        _draft =
            cmd.drafts.firstOrNull ??
            VoiceDraft(
              transcript: cmd.transcript,
              amount: cmd.amount,
              currency: cmd.currency ?? _ctx.homeCurrency,
              homeCurrency: _ctx.homeCurrency,
            );
        await _typeIt();
    }
  }

  // ---- payments --------------------------------------------------------------

  /// "50 at Carrefour and 30 at VOX": each one saved in turn.
  VoiceDraft _queued(List<VoiceDraft> drafts) {
    _queue
      ..clear()
      ..addAll(drafts.skip(1));
    return drafts.first;
  }

  /// Saves [d], or asks for the card first when it is not clear.
  void _take(VoiceDraft d) {
    _draft = d;
    if (d.ready && d.needsCardTap && d.paidBy == null && _cards.isNotEmpty) {
      // Card not said, or more than one fits: one tap, never re-speak.
      setState(() => _stage = _Stage.askCard);
    } else if (d.ready) {
      unawaited(_save(d, accountId: d.cardId));
    } else {
      setState(() => _stage = _Stage.check);
    }
  }

  Future<void> _save(VoiceDraft d, {String? accountId}) async {
    _stopHearing();
    setState(() => _stage = _Stage.saving);
    final repo = _container.read(repositoryProvider);
    final analytics = _container.read(analyticsProvider);
    try {
      final custom = await repo.categories();
      final card = _cards.where((c) => c.id == accountId).firstOrNull;
      final bank = card != null || accountId == null
          ? null
          : (await repo.bankAccounts())
                .where((b) => b.id == accountId)
                .firstOrNull;
      final saved = await saveVoiceDraft(
        repo,
        d,
        categories: custom,
        accountId: accountId,
        cardLabel: card != null
            ? cardLabel(card)
            : bank == null
            ? null
            : sourceBankName(bank: bank.bank, name: bank.name),
        bookRate: _world.bookRate,
      );
      // "Undo that" and "make it 60" mean this sentence from now on.
      _session.logged([for (final b in _batch) b.txId, saved.txId]);
      analytics.track(
        AnalyticsEvent.manualTransactionAdded(category: saved.category.name),
      );
      if (d.isSplit) analytics.track(AnalyticsEvent.splitExpenseAdded);
      // Shows in a bug report's activity log which recogniser heard it.
      analytics.track(
        AnalyticsEvent.voiceHeardBy(OfflineVoiceRecognizer.lastEngine),
      );
      // "Got 200 back from Omar": when Omar owes me on a split, this settles
      // it (with an Undo) and the line stops counting as income; when it is
      // not clear, the app asks once; otherwise it stays money in.
      final who = d.repaidBy;
      if (who != null) {
        unawaited(
          _container
              .read(autoSettleServiceProvider)
              .handle(
                Counterparty(name: who, direction: Direction.credit),
                (saved.amount * 100).round(),
                txId: saved.txId,
              ),
        );
      }
      invalidateLedgerIn(_container);
      // The voice step of setup is done the first time a payment is saved.
      await markVoiceUsed(_container.read(kvStoreProvider));
      unawaited(
        _container
            .read(introMarksProvider.notifier)
            .mark(IntroFact.savedByVoice),
      );
      _container.invalidate(setupProgressProvider);
      if (!mounted) return;
      if (_queue.isNotEmpty) {
        _batch.add(saved);
        _take(_queue.removeAt(0));
        return;
      }
      HapticFeedback.mediumImpact();
      setState(() {
        _saved = saved;
        _stage = _Stage.saved;
      });
      _closeSoon();
    } on Object {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.problem;
        _problem = VoiceProblem.failed;
      });
    }
  }

  /// Any touch on "Recorded" keeps the sheet open.
  void _hold() {
    _closeTimer?.cancel();
    _closeTimer = null;
  }

  Future<void> _undo() async {
    _hold();
    final s = _saved;
    if (s == null) return;
    final repo = _container.read(repositoryProvider);
    // Everything said in that one sentence goes.
    for (final one in [..._batch, s]) {
      try {
        await undoVoiceSaved(repo, one);
      } on Object {
        // Already gone.
      }
    }
    _session.logged(const []);
    invalidateLedgerIn(_container);
    _close();
  }

  Future<void> _undoDone() async {
    _hold();
    final d = _done;
    if (d?.undo == null) return;
    await _work(() async {
      try {
        await d!.undo!();
        _session.undone(d);
      } finally {
        // Also when only part of it could be taken back.
        _refresh();
      }
      _close();
    });
  }

  Future<void> _confirmed() => _work(() async {
    final out = await _asking.apply(_confirm!);
    // Also when it stopped halfway.
    _refresh();
    await _show(out);
  });

  Future<void> _changeCategory() async {
    _hold();
    final s = _saved;
    if (s == null) return;
    final c = await pickCategory(context, selected: s.category);
    if (c == null || !mounted) return;
    try {
      await _container.read(repositoryProvider).recategorise(s.txId, c);
    } on Object {
      return;
    }
    invalidateLedgerIn(_container);
    if (!mounted) return;
    setState(() => _saved = s.copyWith(category: c));
  }

  /// Correct the card after saving, with the usual Paid-with picker.
  Future<void> _changeCard() async {
    _hold();
    final s = _saved;
    if (s == null) return;
    final id = await pickPaidWith(
      context,
      current: s.cardId ?? cashAccountKey,
      amount: s.amount,
      category: s.category,
    );
    if (id == null || !mounted) return;
    try {
      await _container.read(repositoryProvider).setPaymentsCard([s.txId], id);
    } on Object {
      return;
    }
    invalidateLedgerIn(_container);
    if (!mounted) return;
    final card = _cards.where((c) => c.id == id).firstOrNull;
    setState(
      () => _saved = s.copyWith(
        cardId: id == cashAccountKey ? null : id,
        cardLabel: card == null ? 'Cash' : cardLabel(card),
      ),
    );
  }

  /// Fix anything else (the name, amount, day or note) on the payment
  /// itself, with the usual payment sheet.
  Future<void> _edit() async {
    _hold();
    final s = _saved;
    if (s == null) return;
    final nav = Navigator.of(context);
    final root = rootNavigatorKey.currentContext ?? context;
    Transaction? tx;
    try {
      final txs = await _container.read(repositoryProvider).transactions();
      tx = txs.where((t) => t.id == s.txId).firstOrNull;
    } on Object {
      tx = null;
    }
    if (tx == null || !mounted) return;
    final found = tx;
    // Closed first, then the payment opens: a pop still under way would
    // otherwise take the new sheet down instead.
    await nav.maybePop();
    if (!root.mounted) return;
    unawaited(
      showPulseSheet<void>(root, builder: (_) => TxDetailSheet(tx: found)),
    );
  }

  /// The form, filled with what was heard.
  Future<void> _typeIt() async {
    _stopHearing();
    final d = _draft;
    // AED and INR fill the form as said, on the switch (#633). Another
    // currency ("20 dollars"), or a split said in the other of the two
    // (splits are kept in the home currency), is kept in the note for a
    // look, and the amount is typed in the home currency.
    final asSaid =
        d != null &&
        isTypedCurrency(d.currency) &&
        !(d.isSplit && d.currency != d.homeCurrency);
    await _leave(
      (root) => showPulseSheet<void>(
        root,
        builder: (_) => AddManualTxSheet(
          initialAmount: asSaid ? d.amount : null,
          initialCurrency: asSaid ? d.currency : null,
          initialMerchant: d?.merchant,
          initialCategory: SpendCategory.byId(d?.categoryId),
          initialNote: [
            if (d != null && !asSaid && d.amount != null)
              '${d.currency} ${Money.number(d.amount!, decimals: true)}',
            if (d?.note != null) d!.note!,
          ].join(' · '),
        ),
      ),
    );
  }

  /// Tap chips, suggested best card first (cap-aware), with the cards the
  /// words could mean ahead of the rest when it was ambiguous.
  /// A transfer or cash out ranks nothing: your cards as they are.
  List<CreditCard> _orderedCards(VoiceDraft d) {
    if (!voiceIsPurchase(d)) return _cards;
    final cat = SpendCategory.byId(d.categoryId) ?? SpendCategory.other;
    final ranked = rankCardsFor(_cards, cat);
    if (d.cardCandidates.isEmpty) return ranked;
    return [
      for (final c in ranked)
        if (d.cardCandidates.contains(c.id)) c,
      for (final c in ranked)
        if (!d.cardCandidates.contains(c.id)) c,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final heard = _command?.transcript ?? _words;
    void another() {
      _hold();
      _listen();
    }

    final body = switch (_stage) {
      _Stage.ready => _Ready(onStart: _startFromReady),
      _Stage.listening || _Stage.working || _Stage.saving => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          VoiceListeningView(
            words: _words,
            saving: _stage != _Stage.listening,
            savingLabel: _stage == _Stage.saving ? 'Saving…' : 'One moment…',
            onDone: () => _mic.stop(),
          ),
          const VoiceLanguageProgressLine(),
        ],
      ),
      _Stage.askCard => VoiceAskCardView(
        draft: _draft!,
        // Cards bill in AED: cashback is on the AED charge (#633).
        aedAmount: convertPaid(
          _draft!.amount ?? 0,
          _draft!.currency,
          'AED',
          ref.watch(homeMoneyProvider).book,
        ),
        cards: _orderedCards(_draft!),
        banks: [
          if (!voiceIsPurchase(_draft!))
            for (final b
                in ref.watch(bankAccountsProvider).value ??
                    const <BankAccount>[])
              if (b.kind != BankAccountKind.cash) b,
        ],
        onPick: (id) => unawaited(_save(_draft!, accountId: id)),
      ),
      _Stage.saved => VoiceRecordedView(
        saved: _saved!,
        alsoSaved: _batch,
        heard: _batch.isEmpty ? _draft?.transcript ?? '' : _words,
        onUndo: _undo,
        onCategory: _changeCategory,
        onCard: _changeCard,
        onEdit: _saved?.paidBy == null ? _edit : null,
        onAnother: another,
      ),
      _Stage.check => VoiceCheckView(
        draft: _draft!,
        onRetry: _listen,
        onType: _typeIt,
      ),
      _Stage.problem => VoiceProblemView(
        problem: _problem ?? VoiceProblem.failed,
        onRetry: _listen,
        onType: _typeIt,
      ),
      _Stage.clarify => VoiceClarifyView(
        question: _question(_command!),
        heard: heard,
        choices: _choices(_command!),
        words: _answerWords,
        hearing: _hearing,
        onMic: _hearAnswer,
        onType: () {
          _stopHearing();
          unawaited(_finishByHand(_command!));
        },
        typeLabel: switch (_command!.intent) {
          VoiceIntent.ask || VoiceIntent.appChange => 'Ask Pulse',
          VoiceIntent.log ||
          VoiceIntent.transfer ||
          VoiceIntent.none => 'Type it',
          _ => 'Do it by hand',
        },
        onCancel: _close,
      ),
      _Stage.done => VoiceDoneView(
        done: _done!,
        heard: heard,
        onUndo: _done!.undo == null ? null : _undoDone,
        onAnother: another,
      ),
      _Stage.confirm => VoiceConfirmView(
        confirm: _confirm!,
        onYes: _confirmed,
        onNo: _close,
      ),
      _Stage.answer => VoiceAnswerView(
        answer: _answer!,
        onPick: (q) =>
            unawaited(_work(() async => _show(await _asking.answer(q)))),
        onCorrect: () => unawaited(
          _leave(
            (root) => showAssistant(
              root,
              question: 'That is not right: ${_answer!.question}',
            ),
          ),
        ),
        onAnother: another,
      ),
      _Stage.note => VoiceNoteView(
        title: _note,
        heard: heard,
        examples: _showExamples ? voiceExamples : const [],
        offer: VoiceLanguageOffer(
          onOpen: () =>
              unawaited(_leave((root) => openAppRoute(root, Routes.ai))),
        ),
        onRetry: _listen,
        onType: _typeIt,
      ),
    };
    // Hearing, working it out and saving are one picture, not three.
    final picture = switch (_stage) {
      _Stage.working || _Stage.saving => _Stage.listening,
      _ => _stage,
    };
    return Listener(
      onPointerDown: (_) => _hold(),
      // The standard sheet: scrolls when the result card is taller than a
      // small phone, and keeps clear of the home indicator.
      child: SheetScaffold(
        // Full width, so the switcher's centred stack spans the sheet. The
        // scaffold lines content up at the start edge, and each stage is
        // only as wide as its own words: without this the mic, the words
        // and Done sat left of centre on every phone wider than they are
        // (#509).
        child: SizedBox(
          width: double.infinity,
          child: AnimatedSwitcher(
            duration: Motion.base,
            switchInCurve: Motion.curve,
            child: KeyedSubtree(key: ValueKey(picture), child: body),
          ),
        ),
      ),
    );
  }
}

/// The sheet opened by a link: the microphone is off until the person taps.
class _Ready extends StatelessWidget {
  const _Ready({required this.onStart});
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Column(
      key: const Key('voice_ready'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Log by voice',
          style: context.tt.titleMedium?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: Space.xl),
        Semantics(
          button: true,
          label: 'Start listening',
          onTap: onStart,
          excludeSemantics: true,
          child: GestureDetector(
            key: const Key('voice_start'),
            onTap: onStart,
            child: SizedBox(
              width: 120,
              height: 120,
              child: Center(
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.accent,
                  ),
                  child: Icon(
                    Icons.mic_rounded,
                    size: 38,
                    color: c.isDark ? c.bg : Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.xl),
        Text(
          'Tap the microphone and say what you spent',
          textAlign: TextAlign.center,
          style: context.tt.bodyLarge?.copyWith(color: c.textTertiary),
        ),
      ],
    );
  }
}
