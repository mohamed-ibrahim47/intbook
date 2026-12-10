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
    expect(p.system('write_posts'), contains('<<unit N | LABEL>>'));
    expect(p.system('write_posts'), contains('seen before:'));
    expect(p.schema('write_posts')['required'], ['items']);
    expect(p.system('match_books'), contains('NEW BOOK'));
    expect(p.schema('match_books')['required'], ['links']);
  });
}
