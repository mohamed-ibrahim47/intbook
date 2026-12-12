import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/cost.dart';

void main() {
  test('dollars from tokens and per-million prices', () {
    expect(dollars(1000000, 0, 2, 10), 2.0);
    expect(dollars(500000, 100000, 2, 10), closeTo(2.0, 1e-9));
  });

  test('money: two decimals, tiny amounts as <\$0.01', () {
    expect(money(2.2249), r'$2.22');
    expect(money(0.004), r'<$0.01');
    expect(money(0), r'$0.00');
  });

  test('a 300-page book costs about what the picker promises', () {
    expect(estimateBook(300, 0.10, 0.50), inInclusiveRange(0.10, 0.20)); // Haiku 5.5
    expect(estimateBook(300, 2, 10), inInclusiveRange(2.0, 3.5)); // Sonnet 5.5
    expect(estimateBook(300, 4, 20), inInclusiveRange(4.0, 7.0)); // Opus 5.5
    expect(estimateBook(600, 2, 10), closeTo(2 * estimateBook(300, 2, 10), 1e-9));
  });
}
