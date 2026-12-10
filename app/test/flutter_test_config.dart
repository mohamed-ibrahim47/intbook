import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads Roboto and the Material icon font from the Flutter SDK so golden screenshots show real
/// text and icons instead of the test font's boxes.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final root = Platform.environment['FLUTTER_ROOT'] ?? r'D:\dev\flutter';
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      final file = File('$dir/$f');
      if (file.existsSync()) loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await loader.load();
  }

  await load('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf', 'roboto-italic.ttf']);
  await load('MaterialIcons', ['materialicons-regular.otf']);
  // Code blocks ask for 'monospace' (Android resolves it); tests borrow Windows' Consolas when present.
  final mono = FontLoader('monospace');
  for (final f in [r'C:\Windows\Fonts\consola.ttf', r'C:\Windows\Fonts\consolab.ttf']) {
    if (File(f).existsSync()) mono.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await mono.load();
  await testMain();
}
