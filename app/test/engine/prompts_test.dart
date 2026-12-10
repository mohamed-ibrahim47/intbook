import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/engine/prompts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled map prompt and schema load and agree with the builder marker format', () async {
    final p = await Prompts.load(rootBundle);
    expect(p.system('map_chapter'), contains('<<unit N | LABEL>>'));
    expect(p.schema('map_chapter')['required'], ['concepts']);
    expect(() => p.system('nope'), throwsArgumentError);
  });
}
