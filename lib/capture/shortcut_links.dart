import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/env/env.dart';
import '../data/providers.dart' show contentPacksProvider;
import 'capture_source.dart';

/// iOS only imports signed shortcuts from an iCloud share link, and we cannot
/// sign without a Mac or iPhone. So each prebuilt shortcut is built once on a
/// device, shared with "Copy iCloud Link", and its link is put in [Env]. See
/// docs/SHORTCUT_LINKS.md.
///
/// URL schemes Shortcuts supports (Apple "Shortcuts URL scheme"):
/// `shortcuts://` (open), `shortcuts://create-shortcut`,
/// `shortcuts://run-shortcut?name=`, `shortcuts://open-shortcut?name=` and
/// the x-callback-url form of run-shortcut. `shortcuts://create-automation`
/// is not in Apple's list but other budget apps' guides use it for iOS 17+:
/// it opens the New Automation sheet. Where it does not, Shortcuts just
/// opens, and the guide says what to tap.
class ShortcutDeepLinks {
  const ShortcutDeepLinks._();

  static final open = Uri.parse('shortcuts://');
  static final create = Uri.parse('shortcuts://create-shortcut');
  static final createAutomation = Uri.parse('shortcuts://create-automation');

  static Uri run(String name) =>
      Uri.parse('shortcuts://run-shortcut')
          .replace(queryParameters: {'name': name});

  static Uri openShortcut(String name) =>
      Uri.parse('shortcuts://open-shortcut')
          .replace(queryParameters: {'name': name});

  /// Runs [name] with [text] as its input and comes back to Pulse with
  /// `pulse://setup-test?source=..&result=ok|error|cancel`. Shortcuts adds
  /// `errorMessage` to the error link (for example when no shortcut has that
  /// name).
  static Uri runTest(String name, String text, CaptureSource source) {
    String back(String result) => Uri(
      scheme: Env.urlScheme,
      host: setupTestHost,
      queryParameters: {'source': source.name, 'result': result},
    ).toString();
    return Uri.parse('shortcuts://x-callback-url/run-shortcut').replace(
      queryParameters: {
        'name': name,
        'input': 'text',
        'text': text,
        'x-success': back('ok'),
        'x-error': back('error'),
        'x-cancel': back('cancel'),
      },
    );
  }
}

/// Host of the link Shortcuts opens after a setup test run.
const setupTestHost = 'setup-test';

/// Marker the setup test sends through the shortcut. Anything carrying it is
/// recorded as a passed test and never becomes a transaction.
const setupTestMarker = 'PULSE SETUP TEST';

/// Input the setup test sends for each path. It looks like the real thing so
/// it travels the same road, and carries [setupTestMarker].
String setupTestText(CaptureSource s) => s == CaptureSource.bankSms
    ? '$setupTestMarker Purchase of AED 1.00 at TEST using card ending 0000'
    : '$setupTestMarker AED 1.00';

/// What came back from Shortcuts after a setup test run, kept until the guide
/// screen reads it. Shortcuts reopens Pulse with a link, which rebuilds the
/// route, so this lives outside any widget.
class SetupTestReturn {
  SetupTestReturn(this.source, this.result, this.error, this.at);
  final CaptureSource source;

  /// `ok`, `error` or `cancel`.
  final String result;
  final String? error;
  final DateTime at;

  static SetupTestReturn? last;

  /// When each path's test run was started, so a guide rebuilt by the return
  /// link still knows it is mid-test.
  static final startedAt = <CaptureSource, DateTime>{};

  /// Records a `pulse://setup-test` link. Returns the source it was for, or
  /// null when the link is not one.
  static CaptureSource? record(Uri u, {DateTime? now}) {
    if (u.host != setupTestHost && u.path != '/$setupTestHost') return null;
    final q = u.queryParameters;
    final src = CaptureSource.values
        .where((s) => s.name == q['source'])
        .firstOrNull;
    if (src == null) return null;
    last = SetupTestReturn(
      src,
      q['result'] ?? 'ok',
      q['errorMessage'],
      now ?? DateTime.now(),
    );
    return src;
  }

  /// True when the error says the shortcut is not on this phone.
  bool get notFound {
    final e = (error ?? '').toLowerCase();
    return result == 'error' &&
        (e.contains('find') || e.contains('not found') || e.contains('exist'));
  }
}

/// The ready-made shortcuts Pulse offers for one-link setup, from the
/// `capture_setup` content pack so a link can be added or replaced without
/// an app build. iOS 27 lets a shared shortcut carry its automation trigger
/// (it arrives switched off), so on iOS 27 and later setup is: add it, switch
/// it on, test it. Older iOS imports the shortcut without its trigger, so the
/// hand-built guide is used there.
class CaptureSetupPack {
  const CaptureSetupPack({
    this.minIos = 27,
    this.links = const {},
    this.names = const {},
  });

  factory CaptureSetupPack.fromJson(Map<String, Object?>? m) {
    if (m == null) return const CaptureSetupPack();
    final links = <CaptureSource, String>{};
    final names = <CaptureSource, String>{};
    final shortcuts = m['shortcuts'];
    if (shortcuts is Map) {
      for (final s in CaptureSource.values) {
        final e = shortcuts[s.name];
        if (e is! Map) continue;
        final link = e['link'];
        final name = e['name'];
        if (link is String) links[s] = link;
        if (name is String && name.trim().isNotEmpty) names[s] = name.trim();
      }
    }
    final min = m['min_ios'];
    return CaptureSetupPack(
      minIos: min is int ? min : 27,
      links: links,
      names: names,
    );
  }

  /// Oldest iOS major version whose Shortcuts installs a shared automation.
  final int minIos;
  final Map<CaptureSource, String> links;
  final Map<CaptureSource, String> names;

  Uri? linkFor(CaptureSource s) => parseShortcutLink(links[s] ?? '');

  /// The name the shared shortcut has on the phone, used to open and test it.
  String nameFor(CaptureSource s) => names[s] ?? s.shortcutName;

  /// True when [s] can be set up from one link on iOS [iosMajor].
  bool oneLink(CaptureSource s, int? iosMajor) =>
      iosMajor != null && iosMajor >= minIos && linkFor(s) != null;
}

final captureSetupPackProvider = Provider<CaptureSetupPack>(
  (ref) => CaptureSetupPack.fromJson(
    ref.watch(contentPacksProvider).pack('capture_setup'),
  ),
);

/// iOS major version (27 for "Version 27.1 (Build ..)"), or null when this is
/// not an iPhone. Overridden in tests.
final iosMajorVersionProvider = Provider<int?>((ref) {
  if (kIsWeb || !Platform.isIOS) return null;
  return iosMajorFrom(Platform.operatingSystemVersion);
});

/// Reads the major version out of `Platform.operatingSystemVersion`.
int? iosMajorFrom(String v) {
  final m = RegExp(r'(\d+)(?:\.\d+)*').firstMatch(v);
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// Names of the prebuilt shortcuts. They must match docs/SHORTCUT_LINKS.md,
/// because the Back Tap picker and "Run Shortcut" list them by name.
extension CaptureSourceShortcut on CaptureSource {
  String get shortcutName => switch (this) {
    CaptureSource.wallet => 'Pulse Wallet Payment',
    CaptureSource.bankSms => 'Pulse Bank SMS',
    CaptureSource.screenshot => 'Capture to Pulse',
    CaptureSource.nudge => 'Pulse Ask then Capture',
  };
}

/// Accepts only a real iCloud share link; anything else (empty, a leftover
/// placeholder, another host) counts as "not set yet".
Uri? parseShortcutLink(String raw) {
  final u = Uri.tryParse(raw.trim());
  if (u == null || u.scheme != 'https') return null;
  final host = u.host.toLowerCase();
  if (host != 'www.icloud.com' && host != 'icloud.com') return null;
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.length < 2 || segs.first != 'shortcuts') return null;
  if (segs[1].startsWith('REPLACE')) return null;
  return u;
}

class ShortcutLinks {
  const ShortcutLinks(this._raw);

  /// Reads the links from [Env] (dart-defines).
  const ShortcutLinks.fromEnv()
    : _raw = const {
        CaptureSource.wallet: Env.shortcutLinkWallet,
        CaptureSource.bankSms: Env.shortcutLinkBankSms,
        CaptureSource.screenshot: Env.shortcutLinkCapture,
        CaptureSource.nudge: Env.shortcutLinkAskCapture,
      };

  final Map<CaptureSource, String> _raw;

  Uri? linkFor(CaptureSource s) => parseShortcutLink(_raw[s] ?? '');
  bool has(CaptureSource s) => linkFor(s) != null;
}

final shortcutLinksProvider = Provider<ShortcutLinks>(
  (ref) => const ShortcutLinks.fromEnv(),
);

/// Opens a URL outside the app. Overridden in tests.
typedef UrlOpener = Future<bool> Function(Uri uri);

final urlOpenerProvider = Provider<UrlOpener>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// Outcome of the one-link guide's "Test it".
enum RunTestState {
  idle,
  waiting,

  /// The test input came through the shortcut into Pulse.
  passed,

  /// Shortcuts has no shortcut with that name: step 1 was not done.
  notFound,

  /// Shortcuts stopped with another error.
  error,
  cancelled,

  /// The shortcut ran but passed Pulse nothing.
  ranEmpty,

  /// Shortcuts says it ran, or nothing came back, and no input arrived.
  noArrival,
}

/// Pure decision for the one-link "Test it" panel, so it can be unit tested.
RunTestState evaluateRunTest({
  required DateTime? startedAt,
  required DateTime now,
  DateTime? setupTestAt,
  DateTime? emptyRunAt,
  SetupTestReturn? returned,
  Duration okGrace = const Duration(seconds: 8),
  Duration timeout = const Duration(seconds: 45),
}) {
  if (startedAt == null) return RunTestState.idle;
  bool after(DateTime? t) => t != null && !t.isBefore(startedAt);
  if (after(setupTestAt)) return RunTestState.passed;
  if (after(emptyRunAt)) return RunTestState.ranEmpty;
  final r = returned;
  if (r != null && after(r.at)) {
    if (r.notFound) return RunTestState.notFound;
    if (r.result == 'error') return RunTestState.error;
    if (r.result == 'cancel') return RunTestState.cancelled;
    // It ran: give the inbox a moment to be read.
    if (now.difference(r.at) >= okGrace) return RunTestState.noArrival;
    return RunTestState.waiting;
  }
  return now.difference(startedAt) >= timeout
      ? RunTestState.noArrival
      : RunTestState.waiting;
}
