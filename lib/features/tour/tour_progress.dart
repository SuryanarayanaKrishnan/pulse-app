import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../capture/kv_store.dart';
import '../auth/session.dart';

/// The five tabs that each get one tab tip.
///
/// Whether a tip was seen, and whether it may show now, is the intro
/// scheduler's (#664): each tab's tip is the light intro [TipTab.introId]
/// (`tip_<key>`), which reads and writes the old `tips.seen.<key>` flag.
enum TipTab {
  home('home', '/home'),
  budget('budget', '/budget'),
  cards('cards', '/cards'),
  splits('splits', '/splits'),
  wealth('wealth', '/wealth');

  const TipTab(this.key, this.path);
  final String key;
  final String path;

  /// The scheduler's id for this tab's tip.
  String get introId => 'tip_$key';
}

/// Whether the first-run tour was seen. Lives in the same local settings
/// storage as backup and capture flags (`shared_preferences` through
/// [KvStore]), not in the encrypted ledger.
@immutable
class TourProgress {
  const TourProgress({
    this.loaded = false,
    this.storageFailed = false,
    this.tourSeen = false,
  });
  final bool loaded;

  /// Storage could not be read. Fail quiet: show nothing rather than nag.
  final bool storageFailed;
  final bool tourSeen;

  bool get shouldShowTour => loaded && !tourSeen && !storageFailed;

  TourProgress copyWith({bool? tourSeen}) => TourProgress(
    loaded: loaded,
    storageFailed: storageFailed,
    tourSeen: tourSeen ?? this.tourSeen,
  );
}

final tourKvProvider = Provider<KvStore>((ref) => SharedPrefsKvStore());

class TourProgressController extends Notifier<TourProgress> {
  static const tourKey = 'tour.seen';

  @override
  TourProgress build() {
    _ready = _load();
    return const TourProgress();
  }

  late Future<void> _ready;

  /// Completes once the stored state has been read.
  Future<void> get ready => _ready;

  KvStore get _kv => ref.read(tourKvProvider);

  Future<void> _load() async {
    try {
      final kv = _kv;
      var seen = await kv.read(tourKey) == '1';
      if (!seen && await _onOwnMoney(kv)) {
        // The first-run tour lives on the onboarding screen, which people
        // who start from the demo never see: "Start with my money" makes
        // them onboarded straight away. Without this they never got a
        // walkthrough or a Home card (#660). Written so it holds next time.
        seen = true;
        try {
          await kv.write(tourKey, '1');
        } catch (_) {}
      }
      if (!ref.mounted) return;
      // Marked seen while this read was under way (leaving the demo):
      // keep that.
      state = TourProgress(loaded: true, tourSeen: seen || state.tourSeen);
    } catch (_) {
      // No storage (tests, blocked site data): stay out of the way.
      if (ref.mounted) {
        state = const TourProgress(loaded: true, storageFailed: true);
      }
    }
  }

  /// Onboarded and out of the demo, as the session stored it.
  static Future<bool> _onOwnMoney(KvStore kv) async =>
      await kv.read(SessionController.onboardedKey) == '1' &&
      await kv.read(SessionController.demoKey) != '1';

  Future<void> markTourSeen() async {
    state = state.copyWith(tourSeen: true);
    try {
      await _kv.write(tourKey, '1');
    } catch (_) {}
  }
}

final tourProgressProvider =
    NotifierProvider<TourProgressController, TourProgress>(
      TourProgressController.new,
    );
