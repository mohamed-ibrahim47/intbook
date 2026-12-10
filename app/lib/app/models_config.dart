import 'dart:convert';

import 'package:flutter/services.dart';

/// Model-per-task defaults from engine/models.json.
class ModelsConfig {
  const ModelsConfig({required this.geminiCheap, required this.geminiWriter, required this.geminiDaily});

  final String geminiCheap;
  final String geminiWriter;

  /// Free requests per day per model (unverified until the live check).
  final Map<String, int> geminiDaily;

  factory ModelsConfig.fromJson(Map<String, Object?> j) {
    final g = (j['gemini'] as Map).cast<String, Object?>();
    return ModelsConfig(
      geminiCheap: g['cheap'] as String,
      geminiWriter: g['writer'] as String,
      geminiDaily: (g['dailyRequests'] as Map).map((k, v) => MapEntry(k as String, v as int)),
    );
  }

  static Future<ModelsConfig> load(AssetBundle bundle) async =>
      ModelsConfig.fromJson((jsonDecode(await bundle.loadString('assets/engine/models.json')) as Map).cast<String, Object?>());
}
