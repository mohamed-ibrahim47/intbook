import 'provider.dart';

/// Sends [request] and parses the answer with [parse]; an answer that fails to parse
/// (FormatException) is asked for once more, then becomes a non-transient ProviderError.
Future<T> completeParsed<T>(AiProvider provider, AiRequest request, T Function(String json) parse) async {
  FormatException? last;
  for (var attempt = 0; attempt < 2; attempt++) {
    final res = await provider.complete(request);
    try {
      return parse(res.json);
    } on FormatException catch (e) {
      last = e;
    }
  }
  throw ProviderError('${request.task} answer was not valid: ${last?.message}');
}
