import 'package:pulse/data/local/reminders.dart';

/// Reminders kept in a map, as the OS would hold them. [failAfter] makes the
/// next schedule or cancel call after that many calls throw, the way a
/// killed app or a refused OS call stops a save half way.
class KillableReminders implements Reminders {
  final scheduled = <int, String>{};
  int calls = 0;
  int? failAfter;

  void _tick() {
    final f = failAfter;
    if (f != null && calls >= f) {
      throw StateError('app killed (reminder call $calls)');
    }
    calls++;
  }

  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<bool?> allowed() async => true;
  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
  }) async {
    _tick();
    scheduled[id] = '$title|$body|${at.toUtc().toIso8601String()}';
  }

  @override
  Future<void> cancel(int id) async {
    _tick();
    scheduled.remove(id);
  }
}

/// The app being killed: thrown where a save stops half way.
class Killed implements Exception {
  const Killed(this.where);
  final String where;
  @override
  String toString() => 'app killed $where';
}

/// When to kill the app around database writes: right after write number
/// [afterWrite] lands (the row is on disk, nothing after it runs), or right
/// before write number [beforeWrite] (nothing of it lands).
class Killer {
  int? afterWrite, beforeWrite;
  int writes = 0;

  void reset() {
    afterWrite = null;
    beforeWrite = null;
    writes = 0;
  }

  Future<T> write<T>(String what, Future<T> Function() run) async {
    if (beforeWrite == writes + 1) throw Killed('before $what');
    final r = await run();
    writes++;
    if (afterWrite == writes) throw Killed('after $what');
    return r;
  }
}
