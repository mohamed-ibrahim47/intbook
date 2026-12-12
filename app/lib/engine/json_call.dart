import 'provider.dart';

/// The JSON object in [text]: grounded answers can't use a response schema, so the model may wrap
/// the object in a ```json fence or add a sentence around it.
String extractJson(String text) {
  final t = text.trim();
  final start = t.indexOf('{'), end = t.lastIndexOf('}');
  if (start < 0 || end < start) return t;
  return t.substring(start, end + 1);
}

/// Sends [request] and parses the answer with [parse]; an answer that fails to parse
/// (FormatException) is asked for once more, then becomes a non-transient ProviderError.
Future<T> completeParsed<T>(AiProvider provider, AiRequest request, T Function(String json) parse) async {
  FormatException? last;
  for (var attempt = 0; attempt < 2; attempt++) {
    final res = await provider.complete(request);
    try {
      return parse(extractJson(res.json));
    } on FormatException catch (e) {
      last = e;
    }
  }
  throw ProviderError('${request.task} answer was not valid: ${last?.message}');
}
