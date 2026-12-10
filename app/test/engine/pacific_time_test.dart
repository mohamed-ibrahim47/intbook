import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/engine/pacific_time.dart';

void main() {
  test('next Pacific midnight in winter (PST, UTC-8)', () {
    expect(nextPacificMidnight(DateTime.utc(2026, 12, 10, 7, 59)), DateTime.utc(2026, 12, 10, 8));
  });
  test('next Pacific midnight in summer (PDT, UTC-7)', () {
    expect(nextPacificMidnight(DateTime.utc(2026, 7, 1, 6, 59)), DateTime.utc(2026, 7, 1, 7));
  });
  test('the night DST starts (Sunday 8 March 2026)', () {
    expect(nextPacificMidnight(DateTime.utc(2026, 3, 8, 7, 30)), DateTime.utc(2026, 3, 8, 8));
    expect(nextPacificMidnight(DateTime.utc(2026, 3, 8, 9)), DateTime.utc(2026, 3, 9, 7));
  });
  test('the night DST ends (Sunday 1 November 2026)', () {
    expect(nextPacificMidnight(DateTime.utc(2026, 11, 1, 6, 30)), DateTime.utc(2026, 11, 1, 7));
    expect(nextPacificMidnight(DateTime.utc(2026, 11, 1, 7)), DateTime.utc(2026, 11, 2, 8));
  });
  test('exactly at midnight, the next one is a day later', () {
    expect(nextPacificMidnight(DateTime.utc(2026, 12, 10, 8)), DateTime.utc(2026, 12, 11, 8));
  });
  test('previous Pacific midnight starts the current quota window', () {
    expect(previousPacificMidnight(DateTime.utc(2026, 12, 10, 7, 59)), DateTime.utc(2026, 12, 9, 8));
    expect(previousPacificMidnight(DateTime.utc(2026, 12, 10, 8)), DateTime.utc(2026, 12, 10, 8));
    expect(previousPacificMidnight(DateTime.utc(2026, 3, 9, 6)), DateTime.utc(2026, 3, 8, 8));
  });
}
