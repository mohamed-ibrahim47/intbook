import 'dart:convert';

import 'package:flutter/services.dart';

/// Model-per-task defaults from engine/models.json.
class ModelsConfig {
  const ModelsConfig({required this.geminiCheap, required this.geminiWriter, required this.geminiDaily, this.claudeModels = const {}});

  final String geminiCheap;
  final String geminiWriter;

  /// Free requests per day per model (unverified until the live check).
  final Map<String, int> geminiDaily;

  /// Claude API models the reader can pick (id → name and $ per million tokens), in picker order.
  final Map<String, ({String name, double inPerM, double outPerM})> claudeModels;

  factory ModelsConfig.fromJson(Map<String, Object?> j) {
    final g = (j['gemini'] as Map).cast<String, Object?>();
    return ModelsConfig(
      geminiCheap: g['cheap'] as String,
      geminiWriter: g['writer'] as String,
      geminiDaily: (g['dailyRequests'] as Map).map((k, v) => MapEntry(k as String, v as int)),
      claudeModels: {
        for (final e in (((j['claude'] as Map?)?['models'] as Map?) ?? const {}).entries)
          e.key as String: (
            name: (e.value as Map)['name'] as String,
            inPerM: ((e.value as Map)['in'] as num).toDouble(),
            outPerM: ((e.value as Map)['out'] as num).toDouble(),
          )
      },
    );
  }

  static Future<ModelsConfig> load(AssetBundle bundle) async =>
      ModelsConfig.fromJson((jsonDecode(await bundle.loadString('assets/engine/models.json')) as Map).cast<String, Object?>());
}
