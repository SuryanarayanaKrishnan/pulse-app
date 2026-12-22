/// Riverpod wiring for the home currency (#577): the stored setting and a
/// [HomeMoney] that formats in it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/kv_store.dart';
import '../capture/providers.dart' show kvStoreProvider;
import '../core/currency/home_currency.dart';
import '../core/engine/prices.dart';
import 'providers.dart' show priceBookProvider;

/// The person's home currency. Starts as AED (also for everyone who set the
/// app up before the choice existed) and switches once the stored choice is
/// read. Stored in the key-value store under [storageKey], which the backup
/// mirrors (see `mirroredKvKeys`), so a restored phone keeps it.
class HomeCurrencyController extends Notifier<HomeCurrency> {
  static const storageKey = 'home.currency';

  var _touched = false;

  @override
  HomeCurrency build() {
    _load();
    return HomeCurrency.aed;
  }

  KvStore get _kv => ref.read(kvStoreProvider);

  Future<void> _load() async {
    try {
      final raw = await _kv.read(storageKey);
      if (_touched || !ref.mounted || raw == null || raw.isEmpty) return;
      state = HomeCurrency.fromCode(raw);
    } on Object {
      // Storage unavailable: stay on AED, quietly.
    }
  }

  /// Picks [currency] as the home currency and saves it.
  Future<void> set(HomeCurrency currency) async {
    _touched = true;
    state = currency;
    try {
      await _kv.write(storageKey, currency.code);
    } on Object {
      // Not saved; the choice still holds for this session.
    }
  }
}

final homeCurrencyProvider =
    NotifierProvider<HomeCurrencyController, HomeCurrency>(
      HomeCurrencyController.new,
    );

/// Formats and converts in the home currency, with the phone's price book
/// (the bundled one until the cached book has loaded).
final homeMoneyProvider = Provider<HomeMoney>(
  (ref) => HomeMoney(
    ref.watch(homeCurrencyProvider),
    ref.watch(priceBookProvider).value ?? bundledPriceBook(),
  ),
);
