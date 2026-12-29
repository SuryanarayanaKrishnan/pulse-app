/// Riverpod wiring for the home currency: dirhams in this build.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/currency/home_currency.dart';

final homeMoneyProvider = Provider<HomeMoney>(
  (_) => const HomeMoney(HomeCurrency.aed),
);
