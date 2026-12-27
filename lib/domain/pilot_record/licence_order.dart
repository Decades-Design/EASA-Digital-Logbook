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
