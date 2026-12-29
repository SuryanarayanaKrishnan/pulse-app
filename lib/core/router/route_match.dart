/// Whether a screen that opened is the one a feature lives on (#662).
///
/// The path alone was not enough: `/activity?view=calendar` (the calendar)
/// and `/recurring?view=subs` (subscriptions) collapsed into their parent
/// screen, and `/cards?pane=combos` into the Cards tab. A query parameter
/// that picks a view inside a screen makes it a screen of its own; any
/// other parameter (a search, a category filter) does not.
library;

/// Query parameters that pick a view inside a screen.
const routeViewParams = ['view', 'pane'];

/// True when [opened] (a location: path and query) shows [target]'s screen
/// and view: the same path, and the same value (or none) for every
/// [routeViewParams] entry.
bool routeOpens(String target, String opened) {
  final Uri t, o;
  try {
    t = Uri.parse(target);
    o = Uri.parse(opened);
  } on FormatException {
    return false;
  }
  if (t.path != o.path) return false;
  for (final p in routeViewParams) {
    if (t.queryParameters[p] != o.queryParameters[p]) return false;
  }
  return true;
}
