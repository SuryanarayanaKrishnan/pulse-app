/// "What's new": once after an update, one quiet card on Home names what
/// the update added and opens Search filtered to it (#670).
///
/// What counts as new is Search's own "New" mark ([FeatureNews]): catalog
/// features whose [PulseFeature.addedIn] is later than the release the
/// phone ran before this update, and not opened since. So:
///
/// * a fresh install has nothing new, and never sees the card;
/// * an update that added no catalog feature shows nothing;
/// * features already opened before Home was are left out, and with all of
///   them opened there is no card;
/// * the card's moment is the release now running
///   ([FeatureNews.release], the release last seen), so it shows once for
///   each update and the scheduler remembers it (the intro record keeps
///   the moments it showed in).
///
/// The card itself is the intro `whats_new` (`intro/areas/whats_new.dart`),
/// drawn by the Home card ([NudgeCard]). As a what's-new intro it comes
/// before the queue of "worth knowing" cards, after contextual ones (a
/// cashback cap nearly used), within the usual one-a-day budget.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../tour/intro/intro.dart';
import 'feature_catalog.dart';
import 'feature_news.dart';

/// The intro's id: `intro.rec.whats_new` and the analytics `intro` value.
const whatsNewIntroId = 'whats_new';

/// The icon on the card and in Settings.
const whatsNewIcon = Icons.new_releases_outlined;

/// How many features the card names before "and N more".
const whatsNewNamed = 3;

/// What this phone's latest update added that the person has not opened.
@immutable
class WhatsNew {
  const WhatsNew({required this.release, required this.features});

  /// The release now running: the card shows once for it.
  final int release;

  /// New features, in catalog order. Never empty.
  final List<PulseFeature> features;

  /// The scheduler's moment key: one card per release.
  String get momentKey => 'release_$release';

  /// "New in this update: Reports, Goals and Backup".
  String get title => 'New in this update: ${whatsNewList(features)}';

  String get body => features.length == 1
      ? 'See what it does in Search.'
      : 'See what each does in Search.';

  IntroMoment get moment => IntroMoment(momentKey, title: title, body: body);
}

/// "A", "A and B", "A, B and C", "A, B, C and 2 more" (at most [named]
/// names, so the card stays short at large text sizes).
String whatsNewList(List<PulseFeature> features, {int named = whatsNewNamed}) {
  final names = [for (final f in features) f.title];
  if (names.isEmpty) return '';
  if (names.length > named) {
    final rest = names.length - named;
    return '${names.take(named).join(', ')} and $rest more';
  }
  if (names.length == 1) return names.single;
  return '${names.take(names.length - 1).join(', ')} and ${names.last}';
}

/// What is new for [news] in [catalog], or null when nothing is (a fresh
/// install, an update that added nothing, everything already opened, or
/// the news not read yet).
WhatsNew? whatsNewFor(FeatureNews news, List<PulseFeature> catalog) {
  final release = news.release;
  if (!news.loaded || release == null) return null;
  final fresh = [
    for (final f in catalog)
      if (news.isNew(f)) f,
  ];
  if (fresh.isEmpty) return null;
  return WhatsNew(release: release, features: List.unmodifiable(fresh));
}

/// What the card would say now, or null when there is nothing new.
final whatsNewProvider = Provider<WhatsNew?>(
  (ref) => whatsNewFor(
    ref.watch(featureNewsProvider),
    ref.watch(featureCatalogProvider),
  ),
);
