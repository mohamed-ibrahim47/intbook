import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/leitner.dart';

void main() {
  final at = DateTime.utc(2026, 12, 12, 9);

  test('intervals are 1, 3, 7, 14 days', () => expect(leitnerDays, [1, 3, 7, 14]));

  test('a correct answer moves up a box; after the 14-day check no more checks', () {
    expect(nextCheck(box: 0, correct: true, at: at), (box: 1, due: at.add(const Duration(days: 3))));
    expect(nextCheck(box: 1, correct: true, at: at), (box: 2, due: at.add(const Duration(days: 7))));
    expect(nextCheck(box: 2, correct: true, at: at), (box: 3, due: at.add(const Duration(days: 14))));
    expect(nextCheck(box: 3, correct: true, at: at), (box: 4, due: null));
  });

  test('a wrong answer goes back to box 0, due in a day', () {
    for (final b in [0, 1, 2, 3]) {
      expect(nextCheck(box: b, correct: false, at: at), (box: 0, due: at.add(const Duration(days: 1))));
    }
  });

  test('first check is due a day after the concept was seen', () => expect(firstCheck(at), at.add(const Duration(days: 1))));
}
