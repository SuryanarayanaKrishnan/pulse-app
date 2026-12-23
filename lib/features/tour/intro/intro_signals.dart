/// Facts about each intro's feature (used, relevant now, a moment firing),
/// read from the app's own data.
///
/// Empty for now: every intro counts as relevant and unused, with no
/// moment. #662 builds the real facts here (Ask history, goals, round-ups,
/// statements, rules, split groups, backup, app lock, Home tiles, email
/// connections, assets, Plus) and the scheduler starts honouring them with
/// no other change: ids in [IntroSignals.used] stop for good.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'intro.dart';

final introSignalsProvider = Provider<IntroSignals>((ref) => IntroSignals.none);
