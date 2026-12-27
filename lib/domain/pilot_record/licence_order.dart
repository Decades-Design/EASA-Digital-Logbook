/// The order the pilot's licences are shown in everywhere: the primary one
/// first, then [savedOrder] as arranged in Settings, then any licence added
/// since, in the order it was found.
///
/// Presentation only. It never decides which rules apply, and it always lists
/// every id in [held] exactly once.
List<String> orderLicences(
  Iterable<String> held, {
  required String? primaryJurisdictionId,
  required List<String> savedOrder,
}) {
  final remaining = {...held};
  return [
    for (final id in [?primaryJurisdictionId, ...savedOrder])
      if (remaining.remove(id)) id,
    ...remaining,
  ];
}

/// [order] with the licence at [index] swapped with the one above it, or below
/// it when [up] is false. Unchanged at either end.
List<String> moveLicence(List<String> order, int index, {required bool up}) {
  final target = up ? index - 1 : index + 1;
  if (target < 0 || target >= order.length) return order;
  final moved = [...order];
  final id = moved.removeAt(index);
  moved.insert(target, id);
  return moved;
}
