import '../core/engine/everything_found.dart' show FoundSource;
import '../core/engine/provenance.dart';
import '../core/engine/recurring.dart' show Series;
import '../core/engine/recurring_overrides.dart' show RecOverride;
import 'models.dart';

/// Where each detail on a payment or a subscription came from, and how sure
/// Pulse is (#340). The sheets show these lines; the words live in
/// [FieldOrigin].

/// The stored channel names that saw [tx]: its merged list when the
/// repository keeps one and Pulse knows the names, else its own source.
List<String> txWires(Transaction tx) =>
    sourcesFromWires(tx.sources).isNotEmpty ? tx.sources : [tx.source.name];

/// Name, amount and day: read straight from the message or line, so sure,
/// unless the AED is an estimate at today's rate. Yours once you edit them.
FieldOrigin txDetailsOrigin(Transaction tx) => fieldOrigin(
  wires: txWires(tx),
  confidence: tx.foreign?.approximate == true ? 0.6 : 1,
  byYou: tx.edited,
);

/// The category: Pulse's guess at [Transaction.confidence] (sure once you
/// have looked at it), or yours when you picked it, here ([changedHere]) or
/// before.
FieldOrigin txCategoryOrigin(Transaction tx, {bool changedHere = false}) =>
    fieldOrigin(
      wires: txWires(tx),
      confidence: tx.reviewed ? 1 : tx.confidence,
      byYou: changedHere || tx.categoryByYou,
    );

/// A subscription's details, each with its origin. [wires] are the
/// channels that saw its charges; [override] is what the person changed.
class SeriesOrigins {
  const SeriesOrigins({
    required this.price,
    required this.cadence,
    required this.next,
    required this.card,
  });

  final FieldOrigin price, cadence, next, card;

  List<FieldOrigin> get all => [price, cadence, next, card];

  /// One line for the whole subscription: what it was found from and how
  /// sure Pulse is, "Added by you", or that some of it is the person's.
  String summary(Series s) {
    if (s.manual) return 'Added by you';
    final yours = all.where((o) => o.byYou).length;
    final found = price.byYou ? (cadence.byYou ? next : cadence) : price;
    final words = FieldOrigin(
      sources: found.sources,
      sureness: found.sureness,
    ).words;
    if (yours == 0) return words ?? 'Found by Pulse';
    return words == null
        ? 'Some details set by you'
        : '$words · some set by you';
  }
}

SeriesOrigins seriesOrigins(
  Series s, {
  required Iterable<String> wires,
  RecOverride? override,
}) {
  final sources = s.manual
      ? const [FoundSource.manual]
      : sourcesFromWires(wires);
  final sure = s.manual
      ? null
      : surenessOf(
          seriesConfidence(
            occurrences: s.occurrences,
            fixed: s.amountKind == 'fixed',
          ),
        );
  FieldOrigin of(bool byYou, {Sureness? sureness}) => FieldOrigin(
    sources: sources,
    sureness: sureness ?? sure,
    byYou: byYou && !s.manual,
  );
  final o = override;
  return SeriesOrigins(
    price: of(o?.amountMinor != null),
    cadence: of(o?.cadence != null),
    next: of(o?.nextOn != null),
    // The card is read off the latest charge itself.
    card: of(o?.accountId != null, sureness: Sureness.sure),
  );
}
