import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('assets/engine is a byte-identical copy of ../engine', () {
    final src = Directory('../engine'), dst = Directory('assets/engine');
    final files = src.listSync(recursive: true).whereType<File>().toList();
    expect(files, isNotEmpty);
    for (final f in files) {
      final rel = p.relative(f.path, from: src.path);
      expect(File(p.join(dst.path, rel)).existsSync(), isTrue, reason: '$rel missing from assets/engine');
      expect(File(p.join(dst.path, rel)).readAsBytesSync(), f.readAsBytesSync(), reason: rel);
    }
    final extra = dst.existsSync()
        ? dst.listSync(recursive: true).whereType<File>().map((f) => p.relative(f.path, from: dst.path))
            .where((rel) => !File(p.join(src.path, rel)).existsSync()).toList()
        : <String>[];
    expect(extra, isEmpty, reason: 'files in assets/engine that are not in ../engine');
  });
}
