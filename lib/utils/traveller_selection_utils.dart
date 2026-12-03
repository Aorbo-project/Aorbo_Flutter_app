int resolveRequiredTravelerCount({
  required int currentRequiredCount,
  required int selectedCount,
}) {
  if (selectedCount <= 0) {
    return currentRequiredCount;
  }

  return selectedCount > currentRequiredCount ? selectedCount : currentRequiredCount;
}

/// How many saved travellers the checkout shows before "View all" (owner, 3 Dec 2026: the list was too long).
const int shortTravellerCount = 5;

/// The short checkout list: every traveller in [keep] (ticked on this screen), then the newest,
/// up to [limit] (more only when more are ticked). Newest first, so ticking never moves a row.
List<T> shortTravellerList<T>(
  List<T> all, {
  required int? Function(T) idOf,
  required Set<int> keep,
  int limit = shortTravellerCount,
}) {
  final newestFirst = newestTravellersFirst(all, idOf: idOf);
  final shown = <T>{for (final t in newestFirst) if (keep.contains(idOf(t))) t};
  for (final t in newestFirst) {
    if (shown.length >= limit) break;
    shown.add(t);
  }
  return [for (final t in newestFirst) if (shown.contains(t)) t];
}

/// Newest first (ids only ever grow); the same on every server order.
List<T> newestTravellersFirst<T>(List<T> all, {required int? Function(T) idOf}) =>
    [...all]..sort((a, b) => (idOf(b) ?? 0).compareTo(idOf(a) ?? 0));

/// "View all" search: any part of the name, capitals and extra spaces ignored.
List<T> searchTravellers<T>(List<T> all, String query, {required String? Function(T) nameOf}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  return [for (final t in all) if ((nameOf(t) ?? '').toLowerCase().contains(q)) t];
}
