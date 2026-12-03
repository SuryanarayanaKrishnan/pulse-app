import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/sync/sync_transport.dart';

import 'split_share_journey.dart';

/// Two phones share a split group through an in-memory "server". The same
/// journey runs against the real relay in CI (test/live, job "Two phones").
void main() {
  test('two Pulse users share a split group end to end', () async {
    final channels = <String, MemorySyncTransport>{};
    MemorySyncTransport server(String ch, List<int> _) =>
        channels.putIfAbsent(ch, MemorySyncTransport.new);
    await splitShareJourney(
      phoneA: server,
      phoneB: server,
      inspect: (ch, _) async => [...?channels[ch]?.objects.values],
    );
  });
}
