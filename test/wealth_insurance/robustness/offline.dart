import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/data/local/live_prices.dart';
import 'package:pulse/data/local/price_service.dart';
import 'package:pulse/data/providers.dart';

/// Airplane mode: every request fails the way a phone with no network does,
/// at once (no DNS, no route). Counts the tries so a test can tell the app
/// did try.
class OfflineAdapter implements HttpClientAdapter {
  int tries = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    tries++;
    throw DioException.connectionError(
      requestOptions: options,
      reason: 'airplane mode',
      error: const SocketException('Network is unreachable'),
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Gmail with no network: every read fails.
class OfflineMail implements ReceiptSource {
  int tries = 0;
  @override
  bool get isConfigured => true;
  @override
  Future<List<ReceiptMessage>> fetch({
    required DateTime since,
    DateTime? until,
  }) async {
    tries++;
    throw const SocketException('Network is unreachable');
  }
}

/// One phone in airplane mode: the price feed (gold and FX), fund NAVs,
/// public stock and fund sources and Gmail all fail.
class Airplane {
  final net = OfflineAdapter();
  final mail = OfflineMail();
  late final Dio dio = Dio()..httpClientAdapter = net;

  List<Override> get overrides => [
    dioProvider.overrideWithValue(dio),
    publicDioProvider.overrideWithValue(dio),
    priceServiceProvider.overrideWith(
      (ref) => PriceService(store: ref.watch(wealthStoreProvider), dio: dio),
    ),
    fundLookupProvider.overrideWithValue(FundLookup(dio)),
    amfiServiceProvider.overrideWith(
      (ref) =>
          AmfiService(dio: dio, cache: MemoryTextCache(), kv: MemoryKvStore()),
    ),
    livePriceServiceProvider.overrideWith(
      (ref) => LivePriceService(
        wealth: ref.watch(wealthStoreProvider),
        investing: ref.watch(investingStoreProvider),
        amfi: ref.watch(amfiServiceProvider),
        stooq: StooqService(dio),
        kv: MemoryKvStore(),
      ),
    ),
    receiptSourceProvider.overrideWithValue(mail),
  ];
}
