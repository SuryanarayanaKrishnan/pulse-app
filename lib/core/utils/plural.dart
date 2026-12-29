/// "1 day", "2 days", "0 days": a count and its noun, always agreeing (#734).
/// [many] is for nouns that do not just take an s ("category").
String counted(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : many ?? '${one}s'}';
