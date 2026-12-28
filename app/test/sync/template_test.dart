import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/feed_pack.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:path/path.dart' as p;

/// Every file of ../library-template, path → text (forward slashes).
Map<String, String> templateFiles() {
  final root = Directory('../library-template');
  return {
    for (final f in root.listSync(recursive: true).whereType<File>())
      p.relative(f.path, from: root.path).replaceAll(r'\', '/'): f.readAsStringSync()
  };
}

/// A small JSON-schema shape check: type, required, enum, const, properties, items.
List<String> shapeErrors(Object? schema, Object? value, [String at = r'$']) {
  final s = schema as Map;
  final errors = <String>[];
  if (s.containsKey('const') && jsonEncode(s['const']) != jsonEncode(value)) errors.add('$at: expected ${s['const']}');
  if (s['enum'] is List && !(s['enum'] as List).contains(value)) errors.add('$at: $value not in ${s['enum']}');
  switch (s['type']) {
    case 'object':
      if (value is! Map) return [...errors, '$at: not an object'];
      for (final r in (s['required'] as List? ?? const [])) {
        if (!value.containsKey(r)) errors.add('$at: missing $r');
      }
      final props = (s['properties'] as Map? ?? const {});
      for (final e in value.entries) {
        if (props.containsKey(e.key)) errors.addAll(shapeErrors(props[e.key], e.value, '$at.${e.key}'));
      }
    case 'array':
      if (value is! List) return [...errors, '$at: not an array'];
      if (s['items'] != null) {
        for (var i = 0; i < value.length; i++) {
          errors.addAll(shapeErrors(s['items'], value[i], '$at[$i]'));
        }
      }
    case 'string':
      if (value is! String) errors.add('$at: not a string');
    case 'integer':
      if (value is! int) errors.add('$at: not an integer');
    case 'boolean':
      if (value is! bool) errors.add('$at: not a boolean');
  }
  return errors;
}

void main() {
  test('the app bundles every template file, byte for byte, and nothing else', () {
    final bundled = (jsonDecode(File('assets/library_template.json').readAsStringSync()) as Map).cast<String, String>();
    expect(bundled, templateFiles());
  });

  test("the template's engine copy equals ../engine", () {
    final engine = Directory('../engine');
    final files = templateFiles();
    final want = {
      for (final f in engine.listSync(recursive: true).whereType<File>())
        'engine/${p.relative(f.path, from: engine.path).replaceAll(r'\', '/')}': f.readAsStringSync()
    };
    expect({for (final e in files.entries) if (e.key.startsWith('engine/')) e.key: e.value}, want);
  });

  test('the template has the skill, a CLAUDE.md and the empty folders', () {
    expect(templateFiles().keys, containsAll([
      '.claude/skills/intbook/SKILL.md', 'CLAUDE.md', 'books/.gitkeep', 'feed/.gitkeep', 'state/.gitkeep',
    ]));
  });

  test('SKILL.md names both commands and every engine file it uses exists', () {
    final skill = templateFiles()['.claude/skills/intbook/SKILL.md']!;
    expect(skill, startsWith('---\nname: intbook\n'));
    expect(skill, contains('/intbook next'));
    expect(skill, contains('/intbook map'));
    final used = RegExp(r'engine/(?:prompts|schemas)/[\w.]+').allMatches(skill).map((m) => m.group(0)!).toSet();
    expect(used, containsAll(['engine/prompts/map_chapter.md', 'engine/prompts/write_posts.md', 'engine/schemas/feed_pack.json']));
    for (final path in used) {
      expect(File('../$path').existsSync(), isTrue, reason: '$path is named in SKILL.md but missing');
    }
  });

  test('engine/schemas/feed_pack.json accepts what the app writes, every post kind', () {
    final schema = jsonDecode(File('../engine/schemas/feed_pack.json').readAsStringSync());
    final at = DateTime.utc(2026, 12, 12);
    final cite = [const Citation(bookId: 'k', unit: 3, quote: 'leader takes writes')];
    final posts = [
      Post(id: 'k:a#text', conceptId: 'k:a', bookId: 'k', kind: PostKind.text, language: 'en', source: SourceLabel.book,
          citations: cite, title: 't', body: 'b', createdAt: at),
      Post(id: 'k:a#carousel', conceptId: 'k:a', bookId: 'k', kind: PostKind.carousel, language: 'en', source: SourceLabel.book,
          citations: cite, title: 't', body: '', createdAt: at, slides: const [
        Slide(caption: 'one', diagram: Diagram(nodes: [DiagramNode(id: 'a', label: 'A')], edges: [])),
        Slide(caption: 'two'),
      ]),
      Post(id: 'k:a#quiz', conceptId: 'k:a', bookId: 'k', kind: PostKind.quiz, language: 'ar', source: SourceLabel.book,
          citations: cite, title: 't', body: '', createdAt: at,
          quiz: const Quiz(question: 'q', options: ['x', 'y'], answer: 1, explanation: 'e')),
      Post(id: 'k:a#reel', conceptId: 'k:a', bookId: 'k', kind: PostKind.reel, language: 'en', source: SourceLabel.book,
          citations: cite, title: 't', body: '', createdAt: at, scenes: const [ReelScene(caption: 'c', narration: 'n')]),
      Post(id: 'k:a#history', conceptId: 'k:a', bookId: 'k', kind: PostKind.history, language: 'en', source: SourceLabel.web,
          citations: const [], title: 't', body: 'b', createdAt: at,
          links: const [WebSource(title: 'w', url: 'https://example.com')], newer: const NewerNote(text: 'n', url: 'https://example.com/n')),
    ];
    final file = jsonDecode(jsonEncode(postsFileToJson('20261212T000000Z', posts)));
    expect(shapeErrors(schema, file), isEmpty);
    expect(shapeErrors(schema, {'schemaVersion': 1, 'batchId': 'x', 'posts': [{'kind': 'meme'}]}), isNotEmpty);
    final kinds = (((schema as Map)['properties'] as Map)['posts'] as Map)['items']['properties']['kind']['enum'] as List;
    // Answers to the reader's questions and posts of a book's pictures are made in the app and never travel in a pack.
    expect(kinds, [for (final k in PostKind.values) if (k != PostKind.answer && k != PostKind.figure) k.name]);
  });
}
