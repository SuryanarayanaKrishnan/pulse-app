import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/local/database.dart';
import '../../data/statement_password_store.dart';

/// Wipes everything the person put on this phone: ledger rows, saved
/// statement passwords and details, and every remembered flag (onboarding,
/// tips, choices). The card catalog and the database key stay, so the next
/// start is a clean first launch on the same encrypted file.
Future<void> wipeLocalData({
  PulseDatabase? db,
  StatementPasswordStore? passwords,
}) async {
  if (db != null) {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    try {
      await db.transaction(() async {
        for (final t in db.allTables) {
          if (t.actualTableName == 'catalog_cards') continue;
          await db.customStatement('DELETE FROM "${t.actualTableName}"');
        }
      });
      await db.seedDefaults();
    } finally {
      await db.customStatement('PRAGMA foreign_keys = ON');
    }
  }
  try {
    await passwords?.clearDetails();
  } catch (_) {}
  try {
    for (final p in await (passwords?.saved() ?? Future.value(const []))) {
      await passwords!.remove(p.institution);
    }
  } catch (_) {}
  try {
    await (await SharedPreferences.getInstance()).clear();
  } catch (_) {}
}

/// Rebuilds the whole app from scratch (new provider scope), so no screen
/// keeps old state after a reset. Place above the ProviderScope.
class AppRestart extends StatefulWidget {
  const AppRestart({super.key, required this.builder});
  final Widget Function(BuildContext context, Object generation) builder;

  static void restart(BuildContext context) =>
      context.findAncestorStateOfType<_AppRestartState>()?._restart();

  @override
  State<AppRestart> createState() => _AppRestartState();
}

class _AppRestartState extends State<AppRestart> {
  Object _gen = Object();
  void _restart() => setState(() => _gen = Object());

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(_gen), child: widget.builder(context, _gen));
}
