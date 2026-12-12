/// Claude API money (design §5.2: "≈ $X per book"). Pure functions: no Flutter.
library;

/// Dollars for a token count at per-million-token prices.
double dollars(int inputTokens, int outputTokens, double inPerM, double outPerM) =>
    inputTokens / 1e6 * inPerM + outputTokens / 1e6 * outPerM;

/// A rough cost to read a whole book of [units] pages or sections with one model.
///
/// Assumptions (rounded from the prompts' shape): a unit is ≈ 500 tokens of text; the map pass and the
/// writing pass each send the text once, plus prompts, so input ≈ 2.2 × the text; the writer produces a
/// post, a quick check and sometimes a reel per concept, ≈ 1300 output tokens (thinking included) for
/// every 2.5 units.
double estimateBook(int units, double inPerM, double outPerM) {
  final text = units * 500;
  final input = (text * 2.2).round();
  final output = (units / 2.5 * 1300).round();
  return dollars(input, output, inPerM, outPerM);
}

/// "$2.22", or "<$0.01" for a tiny non-zero amount.
String money(double d) => d > 0 && d < 0.01 ? r'<$0.01' : '\$${d.toStringAsFixed(2)}';
