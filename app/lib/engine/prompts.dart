import 'dart:convert';

import 'package:flutter/services.dart';

/// System prompts and JSON schemas from engine/ (bundled as assets/engine/), one pair per task.
class Prompts {
  Prompts._(this._systems, this._schemas);

  /// Tasks whose prompt and schema ship with the app. Add a task here when its files land in engine/.
  static const tasks = ['map_chapter', 'write_posts', 'match_books', 'write_history', 'write_more', 'ask_book'];

  final Map<String, String> _systems;
  final Map<String, Map<String, Object?>> _schemas;

  static Future<Prompts> load(AssetBundle bundle) async {
    final systems = <String, String>{};
    final schemas = <String, Map<String, Object?>>{};
    for (final t in tasks) {
      systems[t] = await bundle.loadString('assets/engine/prompts/$t.md');
      schemas[t] = (jsonDecode(await bundle.loadString('assets/engine/schemas/$t.json')) as Map).cast<String, Object?>();
    }
    return Prompts._(systems, schemas);
  }

  factory Prompts.fromStrings(Map<String, String> systems, Map<String, Map<String, Object?>> schemas) =>
      Prompts._(Map.of(systems), Map.of(schemas));

  bool has(String task) => _systems.containsKey(task);

  String system(String task) => _systems[task] ?? (throw ArgumentError('no prompt for $task'));

  Map<String, Object?> schema(String task) => _schemas[task] ?? (throw ArgumentError('no schema for $task'));
}
