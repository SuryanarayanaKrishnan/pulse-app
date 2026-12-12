import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/network/cloud_access.dart';

void main() {
  // #170: Gmail kept saying "Available once you're signed in" after sign-in,
  // because the first answer was kept for the whole app run.
  test('access follows sign-in without restarting the app', () async {
    var signedIn = false;
    final changes = StreamController<Object?>.broadcast();
    final access = Provider<CloudAccess>(
      (ref) => watchCloudAccess(
        ref,
        changes.stream,
        () => signedIn ? CloudAccess.ready : CloudAccess.signedOut,
      ),
    );
    final c = ProviderContainer();
    addTearDown(c.dispose);
    addTearDown(changes.close);
    final seen = <CloudAccess>[];
    c.listen(access, (_, v) => seen.add(v), fireImmediately: true);

    expect(c.read(access), CloudAccess.signedOut);
    signedIn = true;
    changes.add('signedIn');
    await Future<void>.delayed(Duration.zero);
    expect(c.read(access), CloudAccess.ready);

    signedIn = false;
    changes.add('signedOut');
    await Future<void>.delayed(Duration.zero);
    expect(c.read(access), CloudAccess.signedOut);
    expect(seen, [
      CloudAccess.signedOut,
      CloudAccess.ready,
      CloudAccess.signedOut,
    ]);
  });

  test('an event that changes nothing does not rebuild (no loop)', () async {
    var builds = 0;
    final changes = StreamController<Object?>.broadcast();
    final access = Provider<CloudAccess>((ref) {
      builds++;
      return watchCloudAccess(ref, changes.stream, () => CloudAccess.ready);
    });
    final c = ProviderContainer();
    addTearDown(c.dispose);
    addTearDown(changes.close);
    c.listen(access, (_, _) {});
    for (var i = 0; i < 3; i++) {
      changes.add('tokenRefreshed');
      await Future<void>.delayed(Duration.zero);
    }
    c.read(access);
    expect(builds, 1);
  });

  test('works with no sign-in service at all', () {
    final access = Provider<CloudAccess>(
      (ref) => watchCloudAccess(ref, null, () => CloudAccess.unavailable),
    );
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(access), CloudAccess.unavailable);
  });
}
