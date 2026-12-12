/// Spaced quick checks (design §5.5): simple Leitner boxes. A concept's first check comes a day
/// after it was seen; each correct answer moves it up a box, a wrong one sends it back to box 0.
const leitnerDays = [1, 3, 7, 14];

DateTime firstCheck(DateTime seenAt) => seenAt.add(Duration(days: leitnerDays.first));

/// The box and due time after answering a check in [box]. `due == null` means done: the concept
/// passed its 14-day check and needs no more.
({int box, DateTime? due}) nextCheck({required int box, required bool correct, required DateTime at}) {
  if (!correct) return (box: 0, due: at.add(Duration(days: leitnerDays.first)));
  final next = box + 1;
  if (next >= leitnerDays.length) return (box: next, due: null);
  return (box: next, due: at.add(Duration(days: leitnerDays[next])));
}
