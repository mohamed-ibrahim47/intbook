import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/feed_pack.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/import/extracted_book.dart';

ExtractedBook book(String id) => ExtractedBook(
      bookId: id,
      title: 'Kafka',
      format: 'pdf',
      units: [for (var i = 0; i < 4; i++) TextUnit(bookId: id, index: i, chapter: i < 2 ? 0 : 1, label: 'p. $i', text: 't')],
      chapters: const [
        Chapter(index: 0, title: '1. Meet Kafka', firstUnit: 0, lastUnit: 1),
        Chapter(index: 1, title: '2. Replication', firstUnit: 2, lastUnit: 3),
      ],
    );

ConceptMap sampleMap() {
  const log = Concept(id: 'k:commit log', bookId: 'k', key: 'commit log', name: 'Commit log', summary: 'An append-only log.', units: [0, 1]);
  const isr = Concept(id: 'k:isr', bookId: 'k', key: 'isr', name: 'ISR', summary: 'In-sync replicas.', units: [2]);
  const other = Concept(id: 'd:lsm tree', bookId: 'd', key: 'lsm tree', name: 'LSM tree', summary: 's', units: [5]);
  return ConceptMap(
    concepts: {log.id: log, isr.id: isr, other.id: other},
    prereqs: {
      isr.id: {log.id},
    },
  );
}

void main() {
  test('round trip keeps concepts and prerequisites (only that book)', () {
    final json = jsonDecode(jsonEncode(mapFileToJson('k', book('k'), sampleMap()))) as Map<String, Object?>;
    final back = mapFileFromJson(json);
    expect(back.concepts.keys.toSet(), {'k:commit log', 'k:isr'});
    expect(back.concepts['k:isr'], sampleMap().concepts['k:isr']);
    expect(back.prereqs['k:isr'], {'k:commit log'});
  });

  test('schemaVersion 2 is rejected with FeedPackError', () {
    final json = mapFileToJson('k', book('k'), sampleMap())..['schemaVersion'] = 2;
    expect(() => mapFileFromJson(json), throwsA(isA<FeedPackError>()));
  });

  test('unknown prerequisite id is rejected', () {
    final json = mapFileToJson('k', book('k'), sampleMap());
    ((json['concepts'] as List).last as Map)['prerequisites'] = ['k:nope'];
    expect(() => mapFileFromJson(json), throwsA(isA<FeedPackError>()));
  });

  test('missing field is rejected', () {
    final json = mapFileToJson('k', book('k'), sampleMap());
    ((json['concepts'] as List).first as Map).remove('summary');
    expect(() => mapFileFromJson(json), throwsA(isA<FeedPackError>()));
  });

  test('the JSON has what engine/schemas/feed_pack_map.json requires', () {
    final schema = jsonDecode(File('../engine/schemas/feed_pack_map.json').readAsStringSync()) as Map;
    final json = mapFileToJson('k', book('k'), sampleMap());
    expect(json.keys, containsAll((schema['required'] as List).cast<String>()));
    expect(json['schemaVersion'], feedPackSchemaVersion);
    final conceptSchema = ((schema['properties'] as Map)['concepts'] as Map)['items'] as Map;
    for (final c in (json['concepts'] as List).cast<Map>()) {
      expect(c.keys, containsAll((conceptSchema['required'] as List).cast<String>()));
      expect(c['units'], isA<List<int>>());
      expect(c['prerequisites'], isA<List<String>>());
    }
    final chapterSchema = ((schema['properties'] as Map)['chapters'] as Map)['items'] as Map;
    for (final c in (json['chapters'] as List).cast<Map>()) {
      expect(c.keys, containsAll((chapterSchema['required'] as List).cast<String>()));
    }
  });
}
