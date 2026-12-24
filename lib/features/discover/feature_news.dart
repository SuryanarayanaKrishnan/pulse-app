import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../capture/kv_store.dart';
import '../../core/router/route_match.dart';
import '../auth/session.dart';
import '../onboarding/start_choice.dart' show startChoiceKey;
import '../tour/tour_progress.dart';
import 'feature_catalog.dart';

/// Which catalog features Search marks "New" (#669).
///
/// A feature is new when it came in an update this phone received: its
/// [PulseFeature.addedIn] is later than the release the phone ran before
/// the latest update, and it has not been opened since. A fresh install has
/// nothing new (everything is new to it, so the mark would mean nothing);
/// an install from before this existed counts as having seen everything up
/// to the tester build ([testerBuildRelease]).
///
/// Three keys in the local settings store ([KvStore], like the tour flags):
/// the release this phone was installed on, the release it last ran, and the
/// release features must be newer than to be marked.
abstract final class FeatureNewsKeys {
  static const installRelease = 'features.install_release';
  static const lastReleaseSeen = 'features.last_release_seen';
  static const newSince = 'features.new_since';
  static const usedPrefix = 'features.used.';
}

/// Keys only an install that has already run (a build before this one)
/// can have: the session's remembered steps ([SessionController.load]),
/// the tour, the sample-or-own choice. Read before the session writes its
/// first-run flags.
const _ranBeforeKeys = <String>[
  'session.onboarded',
  'session.demo',
  'session.welcomed',
  'session.signed_in',
  'session.connected',
  'session.sign_in_skipped',
  TourProgressController.tourKey,
  startChoiceKey,
];

/// Records this launch's catalog release. Call once at start-up, before
/// [SessionController.load] (which writes first-run flags of its own), so a
/// brand-new install can be told from an update. Never throws.
Future<void> stampFeatureRelease(
  KvStore kv, {
  int current = currentFeatureRelease,
}) async {
  try {
    final seen = int.tryParse(
      await kv.read(FeatureNewsKeys.lastReleaseSeen) ?? '',
    );
    if (seen == current) return;
    final int since;
    if (seen == null) {
      // First launch of a build that keeps this record. Either a brand-new
      // install or an update from one that did not keep it (the tester
      // build 4c9b43d or older): that one had what the tester build had.
      final updated = await _ranBefore(kv);
      since = updated && testerBuildRelease < current
          ? testerBuildRelease
          : current;
      await kv.write(
        FeatureNewsKeys.installRelease,
        '${updated ? testerBuildRelease : current}',
      );
    } else if (seen < current) {
      // An update: what came after the release it ran is new.
      since = seen;
    } else {
      // Went back to an older build: nothing is new.
      since = current;
    }
    await kv.write(FeatureNewsKeys.newSince, '$since');
    await kv.write(FeatureNewsKeys.lastReleaseSeen, '$current');
  } catch (_) {
    // No storage: nothing is marked new, which is the quiet choice.
  }
}

Future<bool> _ranBefore(KvStore kv) async {
  for (final k in _ranBeforeKeys) {
    if (await kv.read(k) != null) return true;
  }
  for (final t in TipTab.values) {
    // The tab tip's seen flag (see IntroLegacy), kept since the first build.
    if (await kv.read('tips.seen.${t.key}') != null) return true;
  }
  return false;
}

/// The features Search lists and marks New: the catalog. Tests hand in
/// their own, with features from a later release.
final featureCatalogProvider = Provider<List<PulseFeature>>(
  (ref) => pulseFeatures,
);

@immutable
class FeatureNews {
  const FeatureNews({
    this.loaded = false,
    this.newSince,
    this.release,
    this.used = const {},
  });
  final bool loaded;

  /// Features with a later [PulseFeature.addedIn] are new. Null (not
  /// stamped, or unreadable): nothing is new.
  final int? newSince;

  /// The release this phone runs, as [stampFeatureRelease] last recorded
  /// it ([FeatureNewsKeys.lastReleaseSeen]). Null when never stamped.
  final int? release;

  /// Ids opened since they became new.
  final Set<String> used;

  bool isNew(PulseFeature f) {
    final since = newSince;
    return loaded && since != null && f.addedIn > since && !used.contains(f.id);
  }

  FeatureNews copyWith({Set<String>? used}) => FeatureNews(
    loaded: loaded,
    newSince: newSince,
    release: release,
    used: used ?? this.used,
  );
}

class FeatureNewsController extends Notifier<FeatureNews> {
  @override
  FeatureNews build() {
    // After build returns: a store that fails at once must not set state
    // from inside build.
    _ready = Future.microtask(_load);
    return const FeatureNews();
  }

  late Future<void> _ready;

  /// Completes once the stored state has been read.
  Future<void> get ready => _ready;

  KvStore get _kv => ref.read(tourKvProvider);
  List<PulseFeature> get _catalog => ref.read(featureCatalogProvider);

  Future<void> _load() async {
    try {
      final kv = _kv;
      final since = int.tryParse(await kv.read(FeatureNewsKeys.newSince) ?? '');
      final release = int.tryParse(
        await kv.read(FeatureNewsKeys.lastReleaseSeen) ?? '',
      );
      final used = <String>{};
      if (since != null) {
        for (final f in _catalog) {
          if (f.addedIn <= since) continue;
          if (await kv.read('${FeatureNewsKeys.usedPrefix}${f.id}') != null) {
            used.add(f.id);
          }
        }
      }
      if (!ref.mounted) return;
      state = FeatureNews(
        loaded: true,
        newSince: since,
        release: release,
        used: {...used, ...state.used},
      );
    } catch (_) {
      if (ref.mounted) state = const FeatureNews(loaded: true);
    }
  }

  /// The feature was opened (from Search, or its screen by any route): it
  /// is no longer marked new. Only a feature that is new now is recorded.
  Future<void> noteUsed(String id) async {
    final f = _catalog.where((f) => f.id == id).firstOrNull;
    if (f == null) return;
    await _ready;
    if (!ref.mounted || !state.isNew(f)) return;
    state = state.copyWith(used: {...state.used, id});
    try {
      await _kv.write('${FeatureNewsKeys.usedPrefix}$id', '1');
    } catch (_) {}
  }

  /// A screen opened ([location]: its path and query): features that live
  /// on it count as used, a view (`/activity?view=calendar`) only for the
  /// feature that names it ([routeOpens]). Plain tabs and sheet features
  /// are left out (Home is open all the time; Quick add is not the Home
  /// screen); a tab's own view (`/cards?pane=offers`) counts.
  Future<void> noteOpened(String location) async {
    for (final f in _catalog) {
      if (f.action != null) continue;
      if (f.isTab && !_namesView(f.route)) continue;
      if (routeOpens(f.route, location)) await noteUsed(f.id);
    }
  }

  static bool _namesView(String route) {
    final q = Uri.parse(route).queryParameters;
    return routeViewParams.any(q.containsKey);
  }
}

final featureNewsProvider =
    NotifierProvider<FeatureNewsController, FeatureNews>(
      FeatureNewsController.new,
    );
