/// "Show me" from Settings > Tips and walkthroughs (#667): the intro the
/// person asked to see again, waiting for its screen to come up.
///
/// Settings records the request and opens the intro's screen; the surface
/// that draws the intro there (a walkthrough's `CoachHost`, the tab tip's
/// `TipDock`) takes the request once its screen is in front and shows it
/// with `IntroRequest.replay`, which skips every budget and record rule. A
/// request nobody takes (the screen had nothing to point at) lapses after
/// [introReplayFor], so it never fires on some later visit.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How long a "Show me" waits for its screen.
const introReplayFor = Duration(seconds: 10);

/// One pending "Show me".
@immutable
class IntroReplay {
  const IntroReplay(this.id, this.at);

  /// The intro to show again.
  final String id;

  /// When it was asked for.
  final DateTime at;
}

class IntroReplayController extends Notifier<IntroReplay?> {
  /// The clock, for tests.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  @override
  IntroReplay? build() => null;

  /// The person asked to see [id] again. Replaces any earlier request.
  void request(String id) => state = IntroReplay(id, now());

  /// The intro asked for and still waiting, or null.
  String? get pending {
    final r = state;
    return r != null && now().difference(r.at) < introReplayFor ? r.id : null;
  }

  /// Whether [id] is asked for and still waiting.
  bool isPending(String id) => pending == id;

  /// Takes [id]'s request: true when it was pending, and the caller shows
  /// it now. Nobody else will.
  bool take(String id) {
    if (!isPending(id)) return false;
    state = null;
    return true;
  }
}

final introReplayProvider =
    NotifierProvider<IntroReplayController, IntroReplay?>(
      IntroReplayController.new,
    );
