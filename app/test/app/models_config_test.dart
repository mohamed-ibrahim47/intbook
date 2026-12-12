import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/models_config.dart';

void main() {
  test('engine/models.json lists the three Claude models with their prices', () {
    final m = ModelsConfig.fromJson((jsonDecode(File('../engine/models.json').readAsStringSync()) as Map).cast<String, Object?>());
    expect(m.claudeModels.keys, ['claude-haiku-5-5', 'claude-sonnet-5-5', 'claude-opus-5-5']);
    final s = m.claudeModels['claude-sonnet-5-5']!;
    expect((s.name, s.inPerM, s.outPerM), ('Sonnet 5.5', 2.0, 10.0));
    expect((m.claudeModels['claude-haiku-5-5']!.inPerM, m.claudeModels['claude-opus-5-5']!.outPerM), (0.10, 20.0));
  });

  test('a models.json without a claude block still loads (no Claude models)', () {
    final m = ModelsConfig.fromJson({'gemini': {'cheap': 'a', 'writer': 'b', 'dailyRequests': {'a': 1}}});
    expect(m.claudeModels, isEmpty);
  });
}
