import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/normalize.dart';

void main() {
  group('normalizeForMatch', () {
    test('joins an ASCII hyphen line break', () {
      expect(normalizeForMatch('The repli-\ncation  factor'), 'the replication factor');
    });
    test("joins an O'Reilly U+2010 hyphen line break (found in the real books)", () {
      expect(normalizeForMatch('a distributed, partitioned, replicated commit log ser‐\nvice'),
          'a distributed, partitioned, replicated commit log service');
      expect(normalizeForMatch('parti‐\r\ntioned'), 'partitioned');
    });
    test('expands ligatures', () {
      expect(normalizeForMatch('ﬁle ﬂush ﬀ ﬃ ﬄ'), 'file flush ff ffi ffl');
    });
    test('straightens quotes and dashes', () {
      expect(normalizeForMatch('“acks=all” — it’s ‘x’ – y'), '"acks=all" - it\'s \'x\' - y');
    });
    test('drops what some PDFs put where a word is broken', () {
      expect(normalizeForMatch('multiple\u0002choice and em\uFFFEbedding'), 'multiplechoice and embedding');
    });

    test('drops soft hyphens', () {
      expect(normalizeForMatch('soft­hyphen'), 'softhyphen');
    });
    test('collapses whitespace, lowercases and trims', () {
      expect(normalizeForMatch('  a\t\tB\r\n c '), 'a b c');
    });
    test('keeps a hyphen that is not at a line break', () {
      expect(normalizeForMatch('in-sync replicas'), 'in-sync replicas');
    });
  });

  group('conceptKey', () {
    test('singularises the last word', () {
      expect(conceptKey('Replicas'), 'replica');
      expect(conceptKey('Partitioning Strategies'), 'partitioning strategy');
      expect(conceptKey('Kafka Brokers'), 'kafka broker');
    });
    test('drops punctuation but keeps earlier words as they are', () {
      expect(conceptKey('In-Sync Replicas (ISR)'), 'in sync replicas isr');
    });
    test('leaves -ss words and short words alone', () {
      expect(conceptKey('Class'), 'class');
      expect(conceptKey('Bus'), 'bus');
    });
    test('collapses spaces', () {
      expect(conceptKey('  Log   Compaction '), 'log compaction');
    });
  });
}
