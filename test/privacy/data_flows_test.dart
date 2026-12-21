import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/privacy/data_flows.dart';

/// The privacy screen is drawn from [dataFlows]. These tests keep that list
/// honest: every file that can reach the network must be claimed by a flow,
/// and every claim must point at a real file.
void main() {
  final networkImports = RegExp(
    r'''import\s+['"]package:(dio/dio|supabase_flutter/supabase_flutter|posthog_flutter/posthog_flutter|url_launcher/url_launcher|http/http)\.dart['"]|HttpClient\(''',
  );

  String norm(String p) => p.replaceAll('\\', '/');

  final claimed = {for (final f in dataFlows) ...f.code};

  test('every file that can use the network belongs to a listed flow', () {
    final unclaimed = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final rel = norm(e.path);
      if (rel.startsWith('lib/core/privacy/')) continue;
      if (networkImports.hasMatch(e.readAsStringSync()) &&
          !claimed.contains(rel)) {
        unclaimed.add(rel);
      }
    }
    expect(
      unclaimed,
      isEmpty,
      reason:
          'These files can reach the network but no entry in '
          'lib/core/privacy/data_flows.dart claims them. Add or extend a '
          'flow so the privacy screen tells the truth: $unclaimed',
    );
  });

  test('every claimed file exists', () {
    final missing = claimed.where((p) => !File(p).existsSync()).toList();
    expect(missing, isEmpty, reason: 'stale entries: $missing');
  });

  test('every flow says what is sent, what never is, and offline', () {
    final ids = <String>{};
    for (final f in dataFlows) {
      expect(ids.add(f.id), isTrue, reason: 'duplicate id ${f.id}');
      expect(f.title.trim(), isNotEmpty);
      expect(f.leaves.trim(), isNotEmpty, reason: f.id);
      expect(f.never.trim(), isNotEmpty, reason: f.id);
      expect(f.offline.trim(), isNotEmpty, reason: f.id);
      expect(f.code, isNotEmpty, reason: f.id);
    }
  });

  test('anything that carries your data is opt-in', () {
    // Flows that send something derived from the person's own data may never
    // run on their own.
    const mustBeOptIn = {
      'backup',
      'sync',
      'household',
      'vault_relay',
      'gmail',
      'bug_report',
      'usage',
      'learning',
      'splits',
    };
    for (final f in dataFlows.where((f) => mustBeOptIn.contains(f.id))) {
      expect(f.trigger, FlowTrigger.optIn, reason: f.id);
    }
    expect(dataFlows.map((f) => f.id).toSet().containsAll(mustBeOptIn), isTrue);
  });

  test('shop logos are on by default and say so', () {
    // The owner chose logos on by default (Dec 16). The Privacy screen must
    // say it runs until turned off, and only a shop's website is sent.
    final f = dataFlows.singleWhere((f) => f.id == 'merchant_logos');
    expect(f.trigger, FlowTrigger.onByDefault);
    expect(f.trigger.label, 'On until you turn it off');
    expect(f.never, contains('Amounts'));
  });

  test('raw bank messages are never in the synced tables', () {
    final scope = File('lib/core/sync/sync_scope.dart').readAsStringSync();
    final set = scope.substring(scope.indexOf('const syncedTables'));
    expect(set.contains("'raw_ingests'"), isFalse);
    expect(set.contains("'app_settings'"), isFalse);
  });
}
