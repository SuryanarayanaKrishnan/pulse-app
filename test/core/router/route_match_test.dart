import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/router/route_match.dart';

void main() {
  test('the same screen, with or without a filter', () {
    expect(routeOpens('/statements', '/statements'), isTrue);
    expect(routeOpens('/activity', '/activity?category=dining'), isTrue);
    expect(routeOpens('/activity', '/activity?q=coffee'), isTrue);
    expect(routeOpens('/statements', '/budget'), isFalse);
  });

  test('a view is its own screen (#662)', () {
    expect(routeOpens('/activity?view=calendar', '/activity'), isFalse);
    expect(
      routeOpens('/activity?view=calendar', '/activity?view=calendar'),
      isTrue,
    );
    expect(
      routeOpens('/activity?view=calendar', '/activity?view=calendar&q=x'),
      isTrue,
    );
    expect(routeOpens('/activity', '/activity?view=calendar'), isFalse);
    expect(routeOpens('/recurring?view=subs', '/recurring'), isFalse);
    expect(routeOpens('/goals?view=roundups', '/goals'), isFalse);
    expect(routeOpens('/goals', '/goals?view=roundups'), isFalse);
  });

  test('a pane is its own screen', () {
    expect(routeOpens('/cards?pane=combos', '/cards'), isFalse);
    expect(routeOpens('/cards?pane=combos', '/cards?pane=combos'), isTrue);
    expect(routeOpens('/cards?pane=combos', '/cards?pane=offers'), isFalse);
  });

  test('an unreadable location matches nothing', () {
    expect(routeOpens('/cards', 'http://[::1'), isFalse);
  });
}
