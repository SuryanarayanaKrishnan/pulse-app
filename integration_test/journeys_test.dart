import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

// ignore: depend_on_referenced_packages
import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pulse/core/ai/assistant_providers.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/voice/offline_voice_recognizer.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';
import 'package:go_router/go_router.dart';
import 'package:pulse/main.dart' as app;

import 'journeys/qa_journey_driver.dart';
import 'journeys/wealth_journeys.dart';
import 'qa/qa_driver.dart';
import 'qa/qa_fixtures.g.dart';
import 'voice_clips.g.dart';

/// RELEASE QA: every core journey in the REAL app on an iPhone simulator,
/// in the order a new person meets them, recorded as one clip per journey
/// (tool/qa_watch.sh on the Mac). ios-latest is only published when all of
/// them pass (.github/workflows/ios-journeys.yml, called by ios-unsigned.yml).
///
/// Real: app start (main), encrypted database, catalog, parser, pipeline,
/// screens, Pulse's speech model, the Qwen model downloaded in-app, the
/// iPhone capture inbox (the same JSON files the Shortcuts intents write).
/// Stand-ins, because a simulator has no person: recorded speech instead of
/// the microphone, a synthetic PDF instead of the Files picker, a made-up
/// mailbox instead of Google's servers. Each journey prints one QA_RESULT line.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('release QA: every core journey', (t) async {
    final semantics = t.ensureSemantics();
    final qa = Qa(t);
    await qa.init();
    FilePickerPlatform.instance = _QaPicker();
    app.qaOverrides = [
      voiceRecognizerProvider.overrideWith(
        (ref) => OfflineVoiceRecognizer(
          mic: _QaMic.instance,
          fallback: AppleVoiceRecognizer(),
        ),
      ),
    ];

    final results = <String, String?>{};
    final only = const String.fromEnvironment('QA_ONLY');
    Future<void> journey(
      String id,
      Future<void> Function() body, {
      Duration limit = const Duration(minutes: 6),
    }) async {
      if (only.isNotEmpty && !only.split(',').contains(id) && id != 'setup') {
        return;
      }
      // ignore: avoid_print
      print('QA_START $id');
      await qa.clipStart(id);
      String? failure;
      try {
        await body().timeout(
          limit,
          onTimeout: () => throw TestFailure(
            'Stuck for ${limit.inMinutes} min. Saw: ${qa.screen}',
          ),
        );
        final errs = qa.drainErrors();
        if (errs.isNotEmpty) {
          failure = 'Screen errors: ${errs.take(5).join(' || ')}';
        }
      } on Object catch (e, s) {
        failure = '$e'.split('\n').take(8).join(' ');
        // ignore: avoid_print
        print('QA_TRACE $id $s');
      }
      if (failure != null) await qa.shot('FAILED');
      await qa.clipStop();
      results[id] = failure;
      // ignore: avoid_print
      print(
        failure == null
            ? 'QA_RESULT $id PASS'
            : 'QA_RESULT $id FAIL ${failure.replaceAll('\n', ' ')}',
      );
      qa.drainErrors();
      try {
        await qa.reset();
      } on Object catch (e) {
        // ignore: avoid_print
        print('QA_NOTE $id reset failed: $e');
      }
    }

    // ---- 1. First run: demo, Make it yours, guided setup -------------------
    await journey('setup', () async {
      unawaited(app.main());
      // A new install: the launch screen, then the welcome page (#214).
      final welcome = find.byKey(const Key('welcome_demo'));
      if (await qa.waitFor(
        welcome,
        max: const Duration(seconds: 60),
        tappable: true,
      )) {
        await qa.wait(const Duration(seconds: 2));
        await qa.shot('welcome');
        await qa.tap(welcome, 'Look around the demo (welcome)');
      }
      final first = find.byKey(const Key('demo_start'));
      final home = find.byKey(const Key('quick_add'));
      if (!await qa.waitFor(
        first,
        max: const Duration(seconds: 60),
        tappable: true,
      )) {
        await qa.see(home, 'the first screen', max: const Duration(seconds: 5));
      }
      await qa.wait(const Duration(seconds: 2));
      await qa.shot('first-screen');
      if (first.evaluate().isNotEmpty) {
        await qa.tap(first, 'Start with my money (demo bar)');
        await qa.shot('make-it-yours');
        final notNow = find.byKey(const Key('sign_in_not_now'));
        if (await qa.waitFor(notNow, max: const Duration(seconds: 8))) {
          await qa.tap(notNow, 'Not now on sign-in');
        }
      }
      // The setup list: do last month (history first, #449) and the cards,
      // skip the rest.
      var addedCard = false;
      var statement = false;
      for (var step = 0; step < 30; step++) {
        await qa.wait(const Duration(seconds: 1));
        if (find.byKey(const Key('setup-card-search')).evaluate().isNotEmpty &&
            !addedCard) {
          await qa.type(
            find.byKey(const Key('setup-card-search')),
            'Emirates NBD',
            'card search',
          );
          await qa.hideKeyboard();
          final tile = find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('setup-card-') &&
                (w.key! as ValueKey<String>).value != 'setup-card-search',
          );
          await qa.tap(tile, 'an Emirates NBD card tile');
          addedCard = true;
          await qa.shot('picked-card');
          await qa.answerPrompts();
          // The loop takes the cards step's "Next" if it is still there.
          continue;
        }
        // A question first (the card-due reminder after saving cards):
        // answering it can close the screen under it.
        if (await qa.answerPrompts()) continue;
        final cardsNext = find.byKey(const Key('setup-cards-next'));
        if (cardsNext.hitTestable().evaluate().isNotEmpty) {
          await qa.tap(cardsNext, 'Add the picked card');
          continue;
        }
        if (find.byKey(const Key('setup-capture-next')).evaluate().isNotEmpty) {
          await qa.shot('capture-step');
          await qa.tapKey('setup-capture-next');
          continue;
        }
        if (find.byKey(const Key('setup-statement')).evaluate().isNotEmpty &&
            !statement) {
          await qa.tapKey('setup-statement', what: 'Add a statement');
          statement = true;
          await qa.wait(const Duration(seconds: 4));
          await qa.shot('statement-read');
          if (find.byKey(const Key('problem_message')).evaluate().isNotEmpty) {
            throw TestFailure('The statement could not be read: ${qa.screen}');
          }
          continue;
        }
        final next = find.byKey(const Key('setup-next'));
        if (next.evaluate().isNotEmpty) {
          final label = find
              .descendant(of: next, matching: find.byType(Text))
              .evaluate()
              .map((e) => (e.widget as Text).data ?? '')
              .join();
          if ((label.contains('cards') && !addedCard) ||
              ((label.contains('last month') ||
                      label.contains('past months')) &&
                  !statement)) {
            await qa.shot('list');
            await qa.tap(next, label);
          } else {
            await qa.tapKey('setup-skip', what: 'Skip ($label)');
          }
          continue;
        }
        if (find.byKey(const Key('setup-finish')).evaluate().isNotEmpty) {
          await qa.tapKey('setup-finish');
          continue;
        }
        if (await qa.answerPrompts()) continue;
        if (home.hitTestable().evaluate().isNotEmpty) break;
        for (final label in ['Next', 'Continue', 'Skip for now', 'Done']) {
          final b = find.text(label).hitTestable();
          if (b.evaluate().isNotEmpty) {
            await qa.tap(b, label);
            break;
          }
        }
      }
      // Home may ask about a card the statement named (#449 history first).
      await qa.wait(const Duration(seconds: 2));
      for (var i = 0; i < 5 && await qa.answerPrompts(); i++) {}
      await qa.see(home, 'Home with the Add button', tappable: true);
      await qa.shot('home');
      final session = qa.c.read(sessionProvider);
      expect(session.demo, isFalse, reason: 'still in the demo');
      final cards = await qa.c.read(repositoryProvider).myCards();
      expect(
        cards.any((k) => '${k.issuer} ${k.name}'.contains('Emirates NBD')),
        isTrue,
        reason: 'the card picked in setup is not in the wallet: $cards',
      );
      expect(statement, isTrue, reason: 'setup never offered a statement');
      final st = await qa.c.read(repositoryProvider).statements();
      expect(st, isNotEmpty, reason: 'the statement from setup was not kept');
      qa.note('cards after setup: ${cards.map((k) => k.name).join(', ')}');
    });

    // ---- 2. Cards and accounts ---------------------------------------------
    await journey('cards_accounts', () async {
      await qa.go('/cards');
      await qa.shot('cards');
      final add = find.bySemanticsLabel('Add a card or account');
      await qa.tap(add, 'Add a card or account (+ on Cards)');
      await qa.tapText('Credit card');
      await qa.type(
        qa.fieldWithHint('Search by bank or card'),
        'Mashreq',
        'card search',
      );
      final hit = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byWidgetPredicate(
          (w) => w is Text && (w.data ?? '').contains('Mashreq'),
        ),
      );
      await qa.tap(hit, 'a Mashreq card in the results');
      await qa.type(qa.fieldWithHint('1234'), '4321', 'last 4 digits');
      await qa.hideKeyboard();
      await qa.shot('card-form');
      await qa.tapText('Add card');
      await qa.waitGone(find.text('Add card'));
      final repo = qa.c.read(repositoryProvider);
      expect(
        (await repo.myCards()).where((k) => k.last4 == '4321'),
        hasLength(1),
        reason: 'the Mashreq card was not saved',
      );
      await qa.see(find.textContaining('4321'), 'the new card on Cards');

      await qa.tap(add, 'Add a card or account (+ on Cards)');
      await qa.tapText('Bank account or wallet');
      await qa.type(
        qa.fieldWithHint('Bank or provider, like Emirates NBD'),
        'Emirates NBD',
        'bank name',
      );
      await qa.type(
        qa.fieldWithHint('Last 4 digits (optional, matches alerts)'),
        '7788',
        'account last 4',
      );
      await qa.type(qa.fieldWithHint('Balance today'), '5000', 'balance');
      await qa.hideKeyboard();
      await qa.shot('account-form');
      await qa.tapText('Add account');
      await qa.waitGone(find.text('Add account'));
      final accounts = await repo.bankAccounts();
      expect(
        accounts.where((a) => a.last4 == '7788'),
        hasLength(1),
        reason: 'the bank account was not saved: $accounts',
      );
      await qa.wait(const Duration(seconds: 1));
      await qa.shot('wallet-with-account');
      if (find.textContaining('7788').evaluate().isEmpty &&
          find.textContaining('5,000').evaluate().isEmpty) {
        throw TestFailure(
          'The new bank account is not shown on Cards: ${qa.screen}',
        );
      }
    });

    // ---- 3. Add a payment by hand (card optional) --------------------------
    await journey('manual_add', () async {
      await qa.tapKey('quick_add_manual', what: 'Type it (behind the "+")');
      await qa.see(find.text('Add a payment'), 'the Add a payment sheet');
      // Merchant first, then the amount (#427/#451): typing a known shop
      // can set the category, so Groceries is tapped after both.
      await qa.type(
        find.byKey(const Key('manual_merchant')),
        'Spinneys',
        'paid to',
      );
      await qa.type(find.byKey(const Key('manual_amount')), '42.50', 'amount');
      await qa.hideKeyboard();
      await qa.tap(find.widgetWithText(ChoiceChip, 'Groceries'), 'Groceries');
      await qa.hideKeyboard();
      // Paid with: optional, the cards in the wallet.
      final paidWith = find.byKey(const Key('manual_paid_with'));
      final hasCardChoice = await qa.scrollTo(paidWith);
      if (hasCardChoice) {
        await qa.tap(paidWith, 'Paid with');
        final mashreq = (await qa.c.read(repositoryProvider).myCards()).where(
          (k) => k.last4 == '4321',
        );
        if (mashreq.isNotEmpty) {
          await qa.tapKey(
            'paid_with_${mashreq.first.id}',
            what: 'the Mashreq card under Paid with',
          );
        } else {
          await qa.tapText('Mashreq');
        }
        await qa.wait(const Duration(seconds: 1));
      }
      await qa.shot('filled');
      await qa.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Save'),
        ),
        'Save',
      );
      await qa.see(find.textContaining('Added Spinneys'), 'the Added toast');
      await qa.shot('saved');
      final row = (await qa.ledger()).where((x) => x.merchant == 'Spinneys');
      expect(row, hasLength(1), reason: 'Spinneys not on the ledger once');
      expect(row.single.amount, 42.5);
      expect(row.single.category.id, 'groceries');
      await qa.go('/activity');
      await qa.see(find.textContaining('Spinneys'), 'Spinneys on Activity');
      await qa.shot('activity');
      if (!hasCardChoice) {
        throw TestFailure(
          'Add a payment has no optional "Paid with" card, so a hand-logged '
          'payment can never count toward a card or its cashback.',
        );
      }
      final cards = await qa.c.read(repositoryProvider).myCards();
      if (!cards.any((k) => k.id == row.single.cardId)) {
        throw TestFailure(
          'Picked a card under Paid with, but it was not saved.',
        );
      }
    });

    // ---- 4. Bank SMS + Apple Pay: logged once; ads never ------------------
    await journey('capture_dedupe', () async {
      final before = await qa.ledger();
      // What the Wallet automation (Record Apple Pay) writes, then the bank's
      // text for the same payment (Record Bank SMS), then an ad.
      await _inbox({
        'amount': 'AED 120.00',
        'merchant': 'NOON.COM',
        'card': 'Emirates NBD',
      });
      await _resume(qa);
      final tapped = await qa.until(
        () async => (await qa.ledger()).any((x) => x.amount == 120),
        max: const Duration(seconds: 25),
      );
      await qa.go('/home');
      await qa.shot('after-apple-pay');
      expect(tapped, isTrue, reason: 'the Apple Pay tap was never logged');

      await _inbox({
        'kind': 'sms',
        'body': 'Purchase of AED 120.00 with Credit Card ending 1234 at NOON.COM, DUBAI. Avl Cr. Limit is AED 15,000.00',
      });
      await _inbox({
        'kind': 'sms',
        'body': 'Etisalat: Get AED 100 off your next bill when you upgrade today! Offer ends 31 Dec. To opt out send STOP to 1012',
      });
      await _inbox({
        'kind': 'sms',
        'body': 'Purchase of AED 33.00 with Credit Card ending 1234 at ZXQ TRADING LLC, DUBAI. Avl Cr. Limit is AED 14,847.00',
      });
      await _resume(qa);
      await qa.until(
        () async => (await qa.ledger()).any((x) => x.amount == 33),
        max: const Duration(seconds: 25),
      );
      await qa.wait(const Duration(seconds: 3));
      await qa.go('/activity');
      await qa.shot('activity-after-texts');
      final after = await qa.ledger();
      final added = after
          .where((x) => !before.any((b) => b.id == x.id))
          .toList();
      qa.note(
        'added: ${added.map((x) => '${x.merchant} ${x.amount}').join(', ')}',
      );
      expect(
        added.where((x) => x.amount == 120),
        hasLength(1),
        reason: 'Apple Pay + bank text for one payment must be one row: $added',
      );
      final noon = added.where((x) => x.amount == 120).single;
      expect(
        noon.isOwnTransfer || noon.excluded,
        isFalse,
        reason:
            'an Apple Pay purchase at NOON was filed as "${noon.category.label}" '
            '(${noon.isOwnTransfer ? 'own transfer' : ''}${noon.excluded ? ' excluded' : ''}) '
            'and does not count as spending',
      );
      expect(
        added.where((x) => x.amount == 100),
        isEmpty,
        reason: 'an Etisalat ad was logged',
      );
      expect(
        added.where((x) => x.amount == 33),
        hasLength(1),
        reason: 'a real bank text was missed: $added',
      );
    });

    // ---- 5. Review on Home -------------------------------------------------
    await journey('review_home', () async {
      await qa.go('/home');
      final tile = find.byKey(const ValueKey('review-card-home'));
      await qa.see(
        tile,
        'the "to review" tile on Home',
        max: const Duration(seconds: 10),
      );
      await qa.shot('home-review');
      await qa.tap(tile, 'the review tile');
      await qa.shot('review-list');
      final all = find.byKey(const Key('review-accept-all'));
      if (await qa.waitFor(all, max: const Duration(seconds: 5))) {
        await qa.tap(all, 'Looks right (all)');
      } else {
        final ok = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('review-ok-'),
        );
        var n = 0;
        while (ok.evaluate().isNotEmpty && n++ < 10) {
          await qa.tap(ok, 'OK on a review item');
        }
      }
      // "Looks right (all)" only accepts what has a best guess. A possible
      // transfer needs the person's call: answer each one, as a person would.
      var calls = 0;
      while (calls++ < 10) {
        final yes = find.text('Yes, a transfer').hitTestable();
        if (yes.evaluate().isEmpty) break;
        await qa.tap(yes, 'Yes, a transfer');
        await qa.wait(const Duration(seconds: 1));
      }
      if (calls > 1) qa.note('answered ${calls - 1} transfer question(s)');
      await qa.shot('reviewed');
      await qa.go('/home');
      await qa.wait(const Duration(seconds: 2));
      await qa.shot('home-after');
      // "Nothing to review" is the goal; "2 to review" is not.
      if (find
          .textContaining(RegExp(r'^\d+ to review'))
          .evaluate()
          .isNotEmpty) {
        throw TestFailure(
          'Home still says something is to review after reviewing all',
        );
      }
    });

    // ---- 6. Statement PDF upload ------------------------------------------
    await journey('statement', () async {
      final repo = qa.c.read(repositoryProvider);
      Future<void> upload(String expectToast) async {
        await qa.go('/statements');
        // Once a statement is in, last month's card stands above the sources:
        // a scroll down on a small phone, as a person would scroll.
        await qa.scrollTo(find.text('Choose'));
        // Only "Choose" opens the picker (the row itself does nothing).
        await qa.tapText('Choose');
        await qa.see(
          expectToast.isEmpty
              ? find.byKey(const Key('statement_result'))
              : find.textContaining(expectToast),
          'the "$expectToast" note',
        );
        await qa.shot('uploaded');
        if (find.byKey(const Key('problem_message')).evaluate().isNotEmpty) {
          throw TestFailure('The statement could not be read: ${qa.screen}');
        }
      }

      await qa.go('/statements');
      await qa.shot('statements');
      if ((await repo.statements()).isEmpty) {
        // Setup did not read it: read it here.
        await upload('');
      }
      final n0 = (await repo.statements()).length;
      final tx0 = (await qa.ledger()).length;
      expect(n0, greaterThan(0), reason: 'no statement kept after reading it');
      // The same file again: it is recognised, nothing is doubled.
      await upload('already in Pulse');
      expect(
        (await repo.statements()).length,
        n0,
        reason: 'the same statement was kept twice',
      );
      expect(
        (await qa.ledger()).length,
        tx0,
        reason: 'reading the same statement again added payments',
      );
      await qa.wait(const Duration(seconds: 2));
      await qa.shot('statements-after');
    });

    // ---- 7. Gmail fill (made-up mailbox; the app's own reader) ------------
    await journey('gmail_fill', () async {
      final before = await qa.ledger();
      final now = DateTime.now();
      final mail = _QaGmail()
        ..add('g1', now.subtract(const Duration(minutes: 20)), 120, 'NOON.COM')
        ..add('g2', now.subtract(const Duration(days: 3)), 64.25, 'ENOC')
        ..add('g3', now.subtract(const Duration(days: 40)), 210, 'IKEA');
      final svc = GmailFillService(
        db: qa.c.read(localDatabaseProvider)!,
        pipeline: qa.c.read(ingestPipelineProvider)!,
        access: (_) async => GmailAccess(
          token: 'qa',
          email: 'qa@example.com',
          expiresAt: now.add(const Duration(hours: 1)),
        ),
        readerFor: (_) => mail,
      );
      final steps = await svc
          .run(
            const EmailConnection(
              id: 'qa',
              email: 'qa@example.com',
              status: 'active',
            ),
          )
          .toList();
      invalidateLedgerIn(qa.c);
      qa.note(
        'fill: ${steps.isEmpty ? '-' : '${steps.last.phase} read=${steps.last.read} added=${steps.last.added}'}',
      );
      await qa.go('/activity');
      await qa.wait(const Duration(seconds: 2));
      await qa.shot('activity-after-gmail');
      final added = (await qa.ledger())
          .where((x) => !before.any((b) => b.id == x.id))
          .toList();
      qa.note(
        'added: ${added.map((x) => '${x.merchant} ${x.amount}').join(', ')}',
      );
      expect(
        added.where((x) => x.amount == 64.25),
        hasLength(1),
        reason: 'ENOC email missed',
      );
      expect(
        added.where((x) => x.amount == 210),
        hasLength(1),
        reason: 'IKEA email missed',
      );
      if (added.any((x) => x.amount == 120)) {
        final cards = await qa.c.read(repositoryProvider).myCards();
        final noon = (await qa.ledger()).where((x) => x.amount == 120);
        qa.note(
          'NOON rows: ${noon.map((x) => '${x.merchant} card=${x.cardId} '
              'at=${x.date.toIso8601String()} src=${x.source}').join(' | ')}; '
          'cards: ${cards.map((k) => '${k.id} ${k.name} ••${k.last4}').join(', ')}',
        );
      }
      expect(
        added.where((x) => x.amount == 120),
        isEmpty,
        reason: 'the NOON payment already logged by Apple Pay + SMS was added again',
      );
      // Activity opens on the month's green card; three days back is a
      // scroll down on a small phone, as a person would scroll.
      await qa.scrollTo(find.textContaining('ENOC'));
      await qa.see(find.textContaining('ENOC'), 'ENOC on Activity');
    });

    // ---- 8. Voice: real speech model, recorded sentences ------------------
    await journey('voice', () async {
      final repo = qa.c.read(repositoryProvider);
      // Someone who eats at Set Al Sham has it in their history.
      await repo.addManualTransaction(
        merchant: 'Set Al Sham',
        amount: 35,
        category: SpendCategory.dining,
        date: DateTime.now().subtract(const Duration(days: 9)),
      );
      invalidateLedgerIn(qa.c);
      final before = await qa.ledger();

      Future<String> say(String clip, String what) async {
        _QaMic.next = _wav(voiceClips[clip]!);
        await qa.tapKey('quick_voice', what: 'the mic button');
        await qa.see(
          find.byKey(const Key('voice_words')),
          'the listening sheet ($what)',
        );
        await qa.shot('listening-$what');
        // Since "say the card or tap it" (#349), a payment that names no
        // card asks "Which card?" with one-tap chips: tap the suggested one.
        final recorded = find.byKey(const Key('voice_recorded'));
        final askCard = find.byKey(const Key('voice_ask_card'));
        await qa.waitFor(
          find.byWidgetPredicate(
            (w) =>
                w.key == const Key('voice_recorded') ||
                w.key == const Key('voice_ask_card'),
          ),
          max: const Duration(seconds: 45),
        );
        if (askCard.evaluate().isNotEmpty && recorded.evaluate().isEmpty) {
          await qa.shot('which-card-$what');
          final chips = find.descendant(
            of: askCard,
            matching: find.byWidgetPredicate((w) {
              final k = w.key;
              return k is ValueKey<String> &&
                  k.value.startsWith('voice_card_') &&
                  k.value != 'voice_card_chip';
            }),
          );
          await qa.tap(chips.first, 'the suggested card ($what)');
        }
        final done = await qa.waitFor(
          recorded,
          max: const Duration(seconds: 20),
        );
        final words = _text(t, 'voice_words');
        final head = _text(t, 'voice_headline');
        final split = _text(t, 'voice_split');
        qa.note('$what heard="$words" saved="$head" split="$split"');
        await qa.shot('recorded-$what');
        if (!done) {
          throw TestFailure('"$what" was never recorded. Saw: ${qa.screen}');
        }
        await qa.waitGone(
          find.byKey(const Key('voice_recorded')),
          max: const Duration(seconds: 10),
        );
        await qa.wait(const Duration(seconds: 1));
        return '$head $split';
      }

      await say('s01_us_f_clean', 'carrefour');
      await say('s02_gb_m_noisy', 'vox-split-kp');
      await say('s37_in_m2_clean', 'set-al-sham');
      final added = (await qa.ledger())
          .where((x) => !before.any((b) => b.id == x.id))
          .toList();
      qa.note(
        'added: ${added.map((x) => '${x.merchant} ${x.amount} ${x.category.id} mine=${x.spendAmount}').join(', ')}',
      );
      final carrefour = added.where((x) => x.merchant == 'Carrefour');
      expect(carrefour, hasLength(1), reason: '50 AED in Carrefour: $added');
      expect(carrefour.single.amount, 50);
      expect(carrefour.single.category.id, 'groceries');
      final vox = added.where((x) => x.merchant.toLowerCase().contains('vox'));
      expect(vox, hasLength(1), reason: '100 AED at Vox split with KP: $added');
      expect(vox.single.amount, 100);
      expect(vox.single.spendAmount, 50, reason: 'only my half counts');
      final sham = added.where((x) => x.merchant == 'Set Al Sham');
      expect(sham, hasLength(1), reason: '100 at Set Al Sham: $added');
      expect(sham.single.amount, 100, reason: 'heard as ${sham.single.amount}');
      expect(
        sham.single.category.id,
        'dining',
        reason:
            'Set Al Sham was Dining before; voice filed it under ${sham.single.category.id}',
      );
      await qa.go('/activity');
      await qa.shot('activity-after-voice');
    });

    // ---- 9. Splits ----------------------------------------------------------
    await journey('splits', () async {
      final repo = qa.c.read(repositoryProvider);
      Future<Map<String, double>> owed() async {
        final g = await repo.splitGroups();
        return {for (final (m, v) in peopleBalances(g)) m.name: v};
      }

      Future<void> openPayment(String merchant) async {
        await qa.go('/activity');
        await qa.tap(find.text(merchant), '$merchant on Activity');
        await qa.wait(const Duration(seconds: 1));
      }

      // a) From one of my payments: split it with Ali.
      await openPayment('Spinneys');
      await qa.shot('payment');
      await qa.tapKey('split-with-new', what: 'Split this / Someone else');
      if (find.byKey(const Key('split-new-name')).evaluate().isEmpty) {
        await qa.tapKey('split-add-person', what: 'Add someone');
      }
      await qa.type(find.byKey(const Key('split-new-name')), 'Ali', 'name');
      await qa.hideKeyboard();
      await qa.shot('split-with-ali');
      await qa.tapKey('split-save', what: 'Save split');
      await qa.wait(const Duration(seconds: 2));
      expect((await owed())['Ali'], 21.25, reason: 'Ali owes half of 42.50');

      // b) Edit it: the amount was 40.
      var groups = await repo.splitGroups();
      var ali = groups.firstWhere((g) => g.name == 'Ali');
      await qa.go('/group/${ali.id}');
      await qa.shot('group-ali');
      await qa.tap(
        find.byKey(ValueKey('group-expense-${ali.expenses.single.id}')),
        'the split in Ali\'s group',
      );
      await qa.see(find.text('Edit split'), 'Edit split');
      await qa.type(find.byKey(const Key('split-amount')), '40', 'amount');
      await qa.hideKeyboard();
      await qa.tapKey('split-save', what: 'Save');
      await qa.wait(const Duration(seconds: 2));
      expect((await owed())['Ali'], 20.0, reason: 'after editing to 40');

      // c) Re-split from the payment: it was Sara, not Ali.
      await openPayment('Spinneys');
      await qa.tapKey('tx_split_linked', what: 'the split on the payment');
      await qa.tapKey('split-remove', what: 'Remove split');
      await qa.wait(const Duration(seconds: 1));
      await qa.tapKey('split-with-new', what: 'Someone else');
      await qa.type(find.byKey(const Key('split-new-name')), 'Sara', 'name');
      await qa.hideKeyboard();
      await qa.tapKey('split-save', what: 'Save');
      await qa.wait(const Duration(seconds: 2));
      var people = await owed();
      expect(people['Sara'], 21.25, reason: 're-split with Sara: $people');
      expect(people['Ali'] ?? 0, 0, reason: 'Ali no longer owes: $people');

      // d) Uneven: brunch 300, me 150, Ali 100, Sara 50.
      await qa.go('/splits');
      await qa.shot('splits');
      await qa.tapKey('splits-add-expense', what: 'Add a split');
      await qa.type(find.byKey(const Key('split-title')), 'Brunch', 'title');
      await qa.type(find.byKey(const Key('split-amount')), '300', 'amount');
      await qa.hideKeyboard();
      await qa.tapKey('split-between-Ali');
      await qa.tapKey('split-between-Sara');
      await qa.tapKey('split-mode-amounts', what: 'By amount');
      await qa.type(
        find.byKey(const ValueKey('split-share-You')),
        '150',
        'my share',
      );
      await qa.type(
        find.byKey(const ValueKey('split-share-Ali')),
        '100',
        'Ali share',
      );
      await qa.type(
        find.byKey(const ValueKey('split-share-Sara')),
        '50',
        'Sara share',
      );
      await qa.hideKeyboard();
      await qa.see(find.text('Adds up.'), '"Adds up."');
      await qa.shot('uneven');
      await qa.tapKey('split-save', what: 'Save');
      await qa.wait(const Duration(seconds: 2));
      people = await owed();
      expect(people['Ali'], 100.0, reason: 'uneven brunch: $people');
      expect(people['Sara'], 71.25, reason: 'uneven brunch: $people');

      // e) In a group: add one of my payments, and one someone else paid.
      groups = await repo.splitGroups();
      final both = groups.firstWhere(
        (g) =>
            g.members.any((m) => m.name == 'Ali') &&
            g.members.any((m) => m.name == 'Sara'),
      );
      await qa.go('/group/${both.id}');
      await qa.tapKey('group-add-expense', what: 'Add in the group');
      await qa.shot('group-add-choice');
      await qa.tapKey('group-add-from-payments', what: '"One of my payments"');
      final carrefour = (await qa.ledger()).firstWhere(
        (x) => x.merchant == 'Carrefour',
      );
      await qa.tap(
        find.byKey(ValueKey('split-tx-${carrefour.id}')),
        'Carrefour in my payments',
      );
      await qa.tapKey('split-save', what: 'Save');
      await qa.wait(const Duration(seconds: 2));
      // Back in the payment list, ready for another: close it.
      await qa.closeSheets();
      await qa.tapKey('group-add-expense', what: 'Add in the group');
      await qa.tapKey('group-add-new', what: '"Someone else paid"');
      await qa.type(find.byKey(const Key('split-title')), 'Taxi', 'title');
      await qa.type(find.byKey(const Key('split-amount')), '90', 'amount');
      await qa.hideKeyboard();
      await qa.tap(find.byKey(const ValueKey('paid-by-Ali')).last, 'Ali paid');
      await qa.shot('someone-else-paid');
      await qa.tapKey('split-save', what: 'Save');
      await qa.wait(const Duration(seconds: 2));
      people = await owed();
      qa.note('balances: $people');
      // Carrefour 50 three ways: Ali and Sara owe 16.67 each; taxi 90 paid
      // by Ali three ways: I owe Ali 30.
      // The group may settle the simplest way (Sara pays me the 30 she owes
      // Ali, Ali pays me 30 less): what I am owed in total is what must hold.
      final pairwise =
          (people['Ali']! - (100 + 16.67 - 30)).abs() < 0.02 &&
          (people['Sara']! - (71.25 + 16.67)).abs() < 0.02;
      final simplified =
          (people['Ali']! - (100 + 16.67 - 60)).abs() < 0.02 &&
          (people['Sara']! - (71.25 + 16.67 + 30)).abs() < 0.02;
      if (simplified) {
        qa.note(
          'group debts are simplified: Sara shows as owing me the 30 she '
          'owes Ali for the taxi',
        );
      }
      expect(
        pairwise || simplified,
        isTrue,
        reason: 'Ali and Sara balances after the taxi: $people',
      );
      await qa.go('/splits');
      await qa.shot('splits-after');
    });

    // ---- 10. Budget ---------------------------------------------------------
    await journey('budget', () async {
      await qa.go('/budget');
      await qa.shot('budget');
      final build = find.byKey(const Key('budget_build'));
      var door = build;
      if (!await qa.waitFor(build, max: const Duration(seconds: 4))) {
        // With spending already in, the door is lower down the Budget tab.
        door = find.text('Build my budget');
        if (!await qa.scrollTo(door)) {
          final more = find.byKey(const Key('manage_more'));
          if (await qa.scrollTo(more)) await qa.tap(more, 'More');
          await qa.scrollTo(door);
        }
        qa.note(
          'Build my budget is not in reach on Budget once there is spending; found it by scrolling',
        );
      }
      if (door.evaluate().isNotEmpty) {
        await qa.tap(door, 'Build my budget');
        await qa.type(find.byKey(const Key('setup_income')), '12000', 'income');
        await qa.hideKeyboard();
        await qa.shot('setup');
        await qa.tapKey('setup_apply', what: 'Use this budget');
        await qa.wait(const Duration(seconds: 2));
      }
      await qa.go('/budget');
      await qa.shot('budget-after');
      expect(
        build,
        findsNothing,
        reason: 'Build my budget still shown after building it',
      );
      final plan = await qa.c.read(budgetPlanProvider.future);
      expect(plan.plannedMinor, greaterThan(0), reason: 'no planned budget');
      expect(
        plan.spentMinor,
        greaterThan(0),
        reason: 'this month\'s spending is not on the budget',
      );
      qa.note(
        'budget planned=${plan.plannedMinor / 100} spent=${plan.spentMinor / 100}',
      );
    });

    // ---- 10b. Wealth and insurance (#542 to #582) --------------------------
    // A car, an FD, a bond, PPF, the gratuity estimate, a health policy with
    // a paid claim, totals in rupees and back, and deleting it all. Each one
    // removes what it added (integration_test/journeys/wealth_journeys.dart).
    final wealth = QaJourneyDriver(qa);
    for (final w in wealthJourneys) {
      await journey(w.id, () => w.run(wealth));
    }

    // ---- 11. Ask Pulse with the real model ---------------------------------
    await journey('ask_pulse', () async {
      // Plus (test purchase), as a tester does it.
      await qa.go('/plus');
      if (find.text('Pro is on').evaluate().isEmpty &&
          find.text('Switch Pro off (test)').evaluate().isEmpty) {
        await qa.tapText('Continue');
        await qa.tapText('Confirm test purchase');
        await qa.see(find.text('Pro is on'), 'Pro is on');
        await qa.tapText('Done');
      }
      // The model, downloaded in the app.
      await qa.go('/settings/ai');
      await qa.shot('ai-settings');
      final sw = find.byKey(const Key('ai_switch'));
      if (sw.evaluate().isNotEmpty && !(t.widget<Switch>(sw).value)) {
        await qa.tap(sw, 'the on-device AI switch');
      }
      final installed = find.byKey(const Key('ai_model_installed'));
      if (installed.evaluate().isEmpty) {
        // The AI sets itself up after paying; tap only when it
        // has not started on its own.
        await qa.waitFor(
          find.byKey(const Key('ai_progress')),
          max: const Duration(seconds: 10),
        );
        final button = find.byKey(const Key('ai_download_qwen2.5-0.5b'));
        if (button.evaluate().isNotEmpty) {
          await qa.tap(button, 'Download Qwen 0.5B');
        }
        final ok = await qa.waitFor(installed, max: const Duration(minutes: 8));
        if (!ok) throw TestFailure('model never installed: ${qa.screen}');
      }
      await qa.shot('model-installed');
      await qa.go('/home');

      final asks = <(String, String Function(AssistantChat, String route)?)>[
        ('hi', null),
        ('how much did I spend on groceries this month', _number),
        (
          'how much did I spend at Spinneys',
          (c, _) => _last(c).contains('42') ? '' : 'expected 42.50',
        ),
        (
          'show me my budget',
          (_, r) =>
              r.startsWith('/budget') ? '' : 'did not open Budget (at $r)',
        ),
        (
          'open my cards',
          (_, r) => r.startsWith('/cards') ? '' : 'did not open Cards (at $r)',
        ),
        ('what was my biggest expense this month', _number),
        (
          'add 25 aed coffee at starbucks',
          (c, _) => c.pending.isEmpty ? 'nothing to confirm' : '',
        ),
        ('how much is left in my budget', _number),
        (
          'who owes me money',
          (c, _) => _last(c).contains('Ali') || _last(c).contains('Sara')
              ? ''
              : 'no Ali or Sara',
        ),
        ('which card should I use at carrefour', null),
      ];
      final failures = <String>[];
      var i = 0;
      for (final (q, check) in asks) {
        i++;
        await qa.go('/home');
        await qa.tapKey('assistant_button', what: 'Ask');
        if (find
                .byKey(const Key('assistant_needs_plus'))
                .evaluate()
                .isNotEmpty ||
            find
                .byKey(const Key('assistant_needs_model'))
                .evaluate()
                .isNotEmpty) {
          throw TestFailure('Ask Pulse is still locked: ${qa.screen}');
        }
        final ctl = qa.c.read(assistantChatProvider.notifier);
        final n0 = qa.c.read(assistantChatProvider).lines.length;
        await qa.type(find.byKey(const Key('assistant_input')), q, 'question');
        await qa.tapKey('assistant_send', what: 'Send');
        final sw = Stopwatch()..start();
        await qa.until(() {
          final s = qa.c.read(assistantChatProvider);
          return !s.busy && s.lines.length > n0 + 1;
        }, max: const Duration(seconds: 120));
        final chat = qa.c.read(assistantChatProvider);
        final route = _route(t);
        final answer = chat.lines.length > n0 + 1 ? chat.lines.last.text : '';
        qa.note(
          'Q$i "$q" -> "${answer.replaceAll('\n', ' ')}" (${sw.elapsed.inSeconds}s, at $route, proposals=${chat.pending.length})',
        );
        await qa.shot('q$i');
        var why = '';
        if (answer.trim().isEmpty &&
            !route.startsWith('/budget') &&
            !route.startsWith('/cards')) {
          why = 'no answer';
        } else if (answer.toLowerCase().contains('did not understand') ||
            answer.toLowerCase().contains("didn't understand")) {
          why = 'did not understand';
        } else if (check != null) {
          why = check(chat, route);
        }
        if (q.startsWith('add 25') && why.isEmpty) {
          await qa.tapKey('assistant_confirm', what: 'Do it');
          await qa.wait(const Duration(seconds: 2));
          final saved = (await qa.ledger()).any(
            (x) =>
                x.merchant.toLowerCase().contains('starbucks') &&
                x.amount == 25,
          );
          if (!saved) why = 'confirmed, but no Starbucks 25 on the ledger';
        }
        if (why.isNotEmpty) failures.add('Q$i "$q": $why ("$answer")');
        ctl.navigator = null;
        await qa.reset();
      }
      if (failures.isNotEmpty) {
        throw TestFailure(
          '${failures.length} of ${asks.length} questions failed: ${failures.join(' | ')}',
        );
      }
      // Includes the AI download, up to 1.6 GB on a large phone.
    }, limit: const Duration(minutes: 15));

    // ---- 12. Every sheet scrolls to its end on a small screen -------------
    await journey('sheets_scroll', () async {
      final size = t.view.physicalSize / t.view.devicePixelRatio;
      qa.note('screen ${size.width.round()}x${size.height.round()} pt');
      final problems = <String>[];
      Future<void> check(String name, Future<void> Function() open) async {
        try {
          await qa.reset();
          await open();
          await qa.wait(const Duration(seconds: 1));
          final sheet = find.byType(BottomSheet);
          if (sheet.evaluate().isEmpty) {
            problems.add('$name: did not open');
            return;
          }
          final scrolls = find.descendant(
            of: sheet.last,
            matching: find.byType(Scrollable),
          );
          // Take the list once: the finder is lazy, and scrolling builds and
          // drops children while we walk it.
          for (final e in scrolls.evaluate().toList()) {
            if (!e.mounted) continue;
            final s = (e as StatefulElement).state as ScrollableState;
            final p = s.position;
            if (p.axis != Axis.vertical) continue;
            // Built but not laid out yet (nothing on screen to scroll); the
            // reach check below still covers what the person can see.
            if (!p.hasContentDimensions || !p.hasPixels) continue;
            for (
              var k = 0;
              k < 4 &&
                  p.hasContentDimensions &&
                  p.pixels < p.maxScrollExtent - 1;
              k++
            ) {
              p.jumpTo(p.maxScrollExtent);
              await qa.wait(const Duration(milliseconds: 400));
            }
          }
          await qa.shot('end-$name');
          final actions = find.descendant(
            of: sheet.last,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is ButtonStyleButton ||
                  w is TextField ||
                  w is ListTile ||
                  {
                    'PrimaryButton',
                    'ListRow',
                    'ChoiceChip',
                    'ActionChip',
                  }.contains(w.runtimeType.toString()),
            ),
          );
          final all = actions.evaluate().toList();
          if (all.isEmpty) return;
          final lastOne = find.byWidget(all.last.widget);
          if (!onScreen(t, lastOne) ||
              lastOne.hitTestable().evaluate().isEmpty) {
            problems.add(
              '$name: the last control (${all.last.widget.runtimeType}) cannot be reached',
            );
          }
        } on Object catch (e) {
          problems.add('$name: $e'.split('\n').first);
        }
      }

      Future<void> addMenu() async {
        await qa.go('/cards');
        await qa.tap(
          find.bySemanticsLabel('Add a card or account'),
          'Add a card or account',
        );
      }

      await check('add-payment', () => qa.tapKey('quick_add_manual'));
      await check('add-menu', addMenu);
      await check('add-card', () async {
        await addMenu();
        await qa.tapText('Credit card');
      });
      await check('add-account', () async {
        await addMenu();
        await qa.tapText('Bank account or wallet');
      });
      await check('add-asset', () async {
        await addMenu();
        await qa.tapText('Asset or loan');
      });
      await check('payment-detail', () async {
        await qa.go('/activity');
        await qa.tap(find.text('Spinneys'), 'Spinneys');
      });
      await check('new-split', () async {
        await qa.go('/splits');
        await qa.tapKey('splits-add-expense');
        await qa.tapKey('split-between-Ali');
        await qa.tapKey('split-between-Sara');
        await qa.tapKey('split-mode-amounts');
      });
      await check('ask-pulse', () => qa.tapKey('assistant_button'));
      final errs = qa.drainErrors();
      if (errs.isNotEmpty)
        problems.add('screen errors: ${errs.take(4).join(' || ')}');
      if (problems.isNotEmpty) throw TestFailure(problems.join(' | '));
    });

    // ---- the verdict ----------------------------------------------------------
    final failed = results.entries.where((e) => e.value != null).toList();
    // ignore: avoid_print
    print(
      'QA_SUMMARY ${results.length - failed.length}/${results.length} journeys passed',
    );
    semantics.dispose();
    qa.dispose();
    expect(
      failed,
      isEmpty,
      reason: failed.map((e) => '${e.key}: ${e.value}').join('\n'),
    );
  }, timeout: const Timeout(Duration(minutes: 80)));
}

// ---- stand-ins for what a simulator has no person for ----------------------

/// The Files picker: hands over the synthetic statement.
class _QaPicker extends FilePickerPlatform {
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final bytes = base64Decode(qaStatementPdf);
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/card-statement.pdf')..writeAsBytesSync(bytes);
    return [_QaFile(f)];
  }
}

final class _QaFile extends PlatformFile {
  _QaFile(this.file);
  final File file;
  @override
  String get name => file.uri.pathSegments.last;
  @override
  Uri get uri => file.uri;
  @override
  XFile get xFile => XFile(file.path);
  @override
  int? lengthSync() => file.lengthSync();
  @override
  Future<int?> length() async => file.lengthSync();
  @override
  Future<Uint8List> readAsBytes() => file.readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() =>
      file.openRead().map((b) => Uint8List.fromList(b));
}

/// The microphone: plays [next] (16 kHz mono) in real time, then silence,
/// into Pulse's own speech model, the way a person speaking would.
class _QaMic implements PcmSource {
  static final instance = _QaMic();
  static Float32List next = Float32List(0);
  Timer? _timer;

  @override
  Future<bool> start(void Function(Float32List chunk) onChunk) async {
    const chunk = 1600; // 100 ms
    final clip = next;
    var at = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (at < clip.length) {
        final end = math.min(at + chunk, clip.length);
        onChunk(Float32List.sublistView(clip, at, end));
        at = end;
      } else {
        onChunk(Float32List(chunk));
      }
    });
    return true;
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
  }
}

Float32List _wav(String b64) {
  final b = base64Decode(b64);
  final d = ByteData.sublistView(b);
  var p = 12;
  while (p + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(p, p + 4));
    final size = d.getUint32(p + 4, Endian.little);
    if (id == 'data') {
      final out = Float32List(size ~/ 2);
      for (var i = 0; i < out.length; i++) {
        out[i] = d.getInt16(p + 8 + i * 2, Endian.little) / 32768.0;
      }
      return out;
    }
    p += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw StateError('no audio');
}

/// A made-up mailbox with bank alert emails, read through the app's own
/// Gmail fill.
class _QaGmail implements GmailReader {
  final _m = <String, Map<String, Object?>>{};

  void add(String id, DateTime at, double amount, String merchant) {
    final body =
        'Dear Customer, Purchase of AED ${amount.toStringAsFixed(2)} with Credit Card ending 1234 at $merchant, DUBAI. '
        'If you did not make this transaction, call 600 54 0000.';
    _m[id] = {
      'id': id,
      'internalDate': '${at.millisecondsSinceEpoch}',
      'payload': {
        'mimeType': 'text/plain',
        'headers': [
          {'name': 'From', 'value': 'Emirates NBD <alerts@emiratesnbd.com>'},
          {'name': 'Subject', 'value': 'Transaction alert'},
        ],
        'body': {
          'data': base64Url.encode(utf8.encode(body)).replaceAll('=', ''),
        },
      },
    };
  }

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    if (!query.contains('emiratesnbd.com')) return const GmailPage([], null);
    final ids = _m.keys.toList()
      ..sort(
        (a, b) =>
            '${_m[b]!['internalDate']}'.compareTo('${_m[a]!['internalDate']}'),
      );
    return GmailPage(ids, null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async => _m[id]!;
}

// ---- helpers -----------------------------------------------------------------

/// Writes one item the way the iPhone Shortcuts intents do
/// (ios/Runner/ShortcutCapture.swift: one JSON file per payment).
Future<void> _inbox(Map<String, Object?> item) async {
  final dir = Directory(
    '${(await getApplicationSupportDirectory()).path}/PulseInbox',
  )..createSync(recursive: true);
  final id = 'qa-${DateTime.now().microsecondsSinceEpoch}';
  final full = {
    ...item,
    'id': id,
    'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
  };
  File('${dir.path}/$id.json').writeAsStringSync(jsonEncode(full));
}

/// The person comes back to the app (as after a Shortcut ran). Only
/// inactive -> resumed: a paused app draws no frames, so the test could
/// never pump again.
Future<void> _resume(Qa qa) async {
  final b = qa.t.binding;
  b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await qa.wait(const Duration(milliseconds: 500));
  b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await qa.wait(const Duration(seconds: 2));
}

String _text(WidgetTester t, String key) {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) return '';
  final w = f.evaluate().first.widget;
  if (w is Text) return w.data ?? w.textSpan?.toPlainText() ?? '';
  return [
    for (final e
        in find.descendant(of: f.first, matching: find.byType(Text)).evaluate())
      (e.widget as Text).data ?? '',
  ].join(' ');
}

String _last(AssistantChat c) => c.lines.isEmpty ? '' : c.lines.last.text;

String _number(AssistantChat c, String _) =>
    RegExp(r'\d').hasMatch(_last(c)) ? '' : 'no amount in the answer';

String _route(WidgetTester t) {
  try {
    final ctx = t.element(find.byType(Navigator).first);
    return GoRouter.of(ctx).routeInformationProvider.value.uri.path;
  } on Object {
    return '?';
  }
}
