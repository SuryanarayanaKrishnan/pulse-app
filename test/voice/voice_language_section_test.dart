// The "Hindi and Hinglish voice" row in Settings, and its one mention in the
// voice sheet (#720).
import 'dart:async';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/ai/ai_providers.dart' show deviceProfileProvider;
import 'package:pulse/core/ai/ai_settings.dart';
import 'package:pulse/features/voice/voice_language_model.dart';
import 'package:pulse/features/voice/voice_language_providers.dart';
import 'package:pulse/features/voice/voice_language_section.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import '../qa/harness.dart';
import '../support/quick_actions.dart';

const _big = DeviceProfile(ramMb: 7600, is64Bit: true);
const _small = DeviceProfile(ramMb: 3800, is64Bit: true);

class _FakeStore extends VoiceLanguageStore {
  bool installed = false;
  double arrived = 0;
  int installs = 0;
  late VoiceLanguageProgress progress;
  late VoiceLanguageCancel cancel;
  Completer<void> work = Completer<void>();

  @override
  Future<String?> installedDir() async => installed ? '/nowhere' : null;
  @override
  Future<double> downloadedFraction() async => arrived;
  @override
  Future<void> install({
    required VoiceLanguageProgress onProgress,
    required VoiceLanguageCancel cancel,
  }) async {
    installs++;
    progress = onProgress;
    this.cancel = cancel;
    work = Completer<void>();
    await Future.any([work.future, cancel.whenCancelled]);
    if (cancel.isCancelled) throw const VoiceLanguageCancelled();
    installed = true;
  }

  @override
  Future<void> remove() async {
    installed = false;
    arrived = 0;
  }
}

void main() {
  List<Override> overrides(
    _FakeStore store, {
    DeviceProfile phone = _big,
    bool wifi = true,
    List<String> languages = const ['en'],
  }) => [
    voiceLanguageStoreProvider.overrideWithValue(store),
    deviceProfileProvider.overrideWith((ref) async => phone),
    voiceLanguageWifiProvider.overrideWithValue(() async => wifi),
    phoneLanguagesProvider.overrideWithValue(languages),
  ];

  Finder key(String k) => find.byKey(Key(k));

  Future<void> show(
    WidgetTester tester,
    QaApp app,
    String k, {
    double by = 200,
  }) async {
    await tester.scrollUntilVisible(
      key(k),
      by,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(key(k));
    await app.settle(4);
  }

  testWidgets('download, progress, stop, carry on, ready, remove', (
    tester,
  ) async {
    final store = _FakeStore();
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/settings/ai',
      overrides: overrides(store),
    );
    await qaGuard(app, () async {
      await show(tester, app, 'voice_language_download');
      expect(store.installs, 0, reason: 'never by itself');
      expect(find.text('Download (475 MB)'), findsOneWidget);
      expect(find.textContaining('stays on this phone'), findsOneWidget);

      await tester.tap(key('voice_language_download'));
      await app.settle(4);
      store.progress(false, 0.42);
      await app.settle(4);
      expect(find.textContaining('Downloading, 42%'), findsOneWidget);
      store.progress(true, 0.1);
      await app.settle(4);
      expect(find.textContaining('Unpacking, 10%'), findsOneWidget);

      store.arrived = 0.6;
      await show(tester, app, 'voice_language_stop');
      await tester.tap(key('voice_language_stop'));
      await app.settle(4);
      expect(find.text('Carry on (190 MB left)'), findsOneWidget);

      await show(tester, app, 'voice_language_download');
      await tester.tap(key('voice_language_download'));
      await app.settle(4);
      store.work.completeError(
        const VoiceLanguageException(VoiceLanguageProblem.space),
      );
      await app.settle(4);
      expect(find.textContaining('Not enough free space'), findsOneWidget);

      await show(tester, app, 'voice_language_download');
      await tester.tap(key('voice_language_download'));
      await app.settle(4);
      store.work.complete();
      await app.settle(4);
      expect(find.textContaining('On. Takes 682 MB'), findsOneWidget);
      expect(key('voice_language_download'), findsNothing);

      await show(tester, app, 'voice_language_remove');
      await tester.tap(key('voice_language_remove'));
      await app.settle(4);
      expect(store.installed, isTrue, reason: 'asks first');
      await tester.tap(key('voice_language_remove_ok'));
      await app.settle(6);
      expect(store.installed, isFalse);
      expect(find.text('Download (475 MB)'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('not on Wi-Fi: asks before using mobile data', (tester) async {
    final store = _FakeStore();
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/settings/ai',
      overrides: overrides(store, wifi: false),
    );
    await qaGuard(app, () async {
      await show(tester, app, 'voice_language_download');
      await tester.tap(key('voice_language_download'));
      await app.settle(4);
      expect(find.textContaining('475 MB of your mobile data'), findsOneWidget);
      await tester.tap(find.text('Wait for Wi-Fi'));
      await app.settle(4);
      expect(store.installs, 0);
      await tester.tap(key('voice_language_download'));
      await app.settle(4);
      await tester.tap(key('voice_language_mobile_ok'));
      await app.settle(4);
      expect(store.installs, 1);
      store.cancel.cancel();
      await app.settle(4);
    });
    await shutDown(tester);
  });

  testWidgets('too little memory: says why, offers nothing', (tester) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/settings/ai',
      overrides: overrides(_FakeStore(), phone: _small),
    );
    await qaGuard(app, () async {
      await show(tester, app, 'voice_language_row');
      expect(find.textContaining('6 GB of memory or more'), findsOneWidget);
      expect(key('voice_language_download'), findsNothing);
    });
    await shutDown(tester);
  });

  for (final dark in [false, true]) {
    testWidgets('320 pt, 2x text, ${dark ? 'dark' : 'light'}: nothing cut', (
      tester,
    ) async {
      final store = _FakeStore()..arrived = 0.3;
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/settings/ai',
        dark: dark,
        size: const Size(640, 1136),
        dpr: 2,
        textScale: 2,
        overrides: overrides(store),
      );
      await qaGuard(app, () async {
        // An overflow fails the test by itself; the words must be whole too.
        void whole() {
          for (final p in tester.renderObjectList<RenderParagraph>(
            find.descendant(
              of: find.byType(VoiceLanguageSection),
              matching: find.byType(RichText),
            ),
          )) {
            expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
          }
        }

        await show(tester, app, 'voice_language_row');
        whole();
        await show(tester, app, 'voice_language_download');
        whole();
        await tester.tap(key('voice_language_download'));
        await app.settle(4);
        store.progress(true, 0.5);
        await show(tester, app, 'voice_language_stop');
        whole();
        store.work.complete();
        await app.settle(4);
        await show(tester, app, 'voice_language_remove', by: -100);
        whole();
        expect(
          tester.getSize(key('voice_language_remove')).height,
          greaterThanOrEqualTo(44),
        );
      });
      await shutDown(tester);
    });
  }

  Future<(QaApp, FakeVoiceRecognizer)> nothingDone(
    WidgetTester tester,
    List<String> languages, {
    double textScale = 1,
    Size size = const Size(1170, 2532),
    double dpr = 3,
  }) async {
    final mic = FakeVoiceRecognizer();
    final app = await launchApp(
      tester,
      data: QaData.empty,
      textScale: textScale,
      size: size,
      dpr: dpr,
      overrides: [
        voiceRecognizerProvider.overrideWithValue(mic),
        // Off Wi-Fi: on it, the download starts by itself instead.
        ...overrides(_FakeStore(), languages: languages, wifi: false),
      ],
    );
    await tapQuickAction(tester, 'quick_voice');
    await app.settle(6);
    mic.say('kya haal hai');
    await app.settle(8);
    return (app, mic);
  }

  testWidgets('the voice sheet mentions it once, where the phone has Hindi', (
    tester,
  ) async {
    final (app, mic) = await nothingDone(tester, ['en', 'hi']);
    await qaGuard(app, () async {
      expect(key('voice_note_stage'), findsOneWidget);
      expect(key('voice_language_offer'), findsOneWidget);
      await tester.ensureVisible(key('voice_language_offer_no'));
      await app.settle(2);
      await tester.tap(key('voice_language_offer_no'));
      await app.settle(4);
      expect(key('voice_language_offer'), findsNothing);

      await tester.ensureVisible(key('voice_retry'));
      await tester.tap(key('voice_retry'));
      await app.settle(6);
      mic.say('kya haal hai');
      await app.settle(8);
      expect(key('voice_note_stage'), findsOneWidget);
      expect(key('voice_language_offer'), findsNothing, reason: 'once, ever');
    });
    await shutDown(tester);
  });

  testWidgets('its "See it" opens the setting', (tester) async {
    final (app, _) = await nothingDone(
      tester,
      ['hi'],
      textScale: 2,
      size: const Size(640, 1136),
      dpr: 2,
    );
    await qaGuard(app, () async {
      await tester.ensureVisible(key('voice_language_offer_open'));
      await app.settle(2);
      await tester.tap(key('voice_language_offer_open'));
      await app.settle(10);
      await show(tester, app, 'voice_language_row');
    });
    await shutDown(tester);
  });

  testWidgets('no Hindi on the phone: not a word about it', (tester) async {
    final (app, _) = await nothingDone(tester, ['en', 'ar']);
    await qaGuard(app, () async {
      expect(key('voice_note_stage'), findsOneWidget);
      expect(key('voice_language_offer'), findsNothing);
    });
    await shutDown(tester);
  });

  Future<QaApp> openVoice(
    WidgetTester tester,
    _FakeStore store, {
    DeviceProfile phone = _big,
    bool wifi = true,
    double textScale = 1,
    Size size = const Size(1170, 2532),
    double dpr = 3,
  }) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      textScale: textScale,
      size: size,
      dpr: dpr,
      overrides: [
        voiceRecognizerProvider.overrideWithValue(FakeVoiceRecognizer()),
        ...overrides(store, phone: phone, wifi: wifi),
      ],
    );
    await tapQuickAction(tester, 'quick_voice');
    await app.settle(8);
    return app;
  }

  testWidgets('first voice use on Wi-Fi: it downloads, and Stop is for good', (
    tester,
  ) async {
    final store = _FakeStore();
    final app = await openVoice(
      tester,
      store,
      textScale: 2,
      size: const Size(640, 1136),
      dpr: 2,
    );
    await qaGuard(app, () async {
      expect(store.installs, 1);
      store.progress(false, 0.42);
      await app.settle(4);
      expect(key('voice_listening'), findsOneWidget, reason: 'English works');
      expect(find.textContaining('42% of 475 MB'), findsOneWidget);
      await tester.ensureVisible(key('voice_language_line_stop'));
      await app.settle(2);
      await tester.tap(key('voice_language_line_stop'));
      await app.settle(6);
      expect(key('voice_language_line'), findsNothing);
      expect(store.cancel.isCancelled, isTrue);

      await app.container.read(voiceLanguageProvider.notifier).autoStart();
      await app.settle(4);
      expect(store.installs, 1, reason: 'stopped means stopped');
    });
    await shutDown(tester);
  });

  testWidgets('a download that broke off carries on the next time', (
    tester,
  ) async {
    final store = _FakeStore();
    final app = await openVoice(tester, store);
    await qaGuard(app, () async {
      store.work.completeError(
        const VoiceLanguageException(VoiceLanguageProblem.network),
      );
      await app.settle(4);
      expect(key('voice_language_line'), findsNothing);
      await app.container.read(voiceLanguageProvider.notifier).autoStart();
      await app.settle(4);
      expect(store.installs, 2);
    });
    await shutDown(tester);
  });

  for (final (why, phone, wifi, installed) in [
    ('on mobile data', _big, false, false),
    ('on a phone with too little memory', _small, true, false),
    ('when it is already there', _big, true, true),
  ]) {
    testWidgets('nothing starts by itself $why', (tester) async {
      final store = _FakeStore()..installed = installed;
      final app = await openVoice(tester, store, phone: phone, wifi: wifi);
      await qaGuard(app, () async {
        expect(store.installs, 0);
        expect(key('voice_language_line'), findsNothing);
      });
      await shutDown(tester);
    });
  }
}
