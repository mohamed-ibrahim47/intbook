// Copies ../engine (the single source of prompts and schemas) into assets/engine.
// Run from app/: dart run tool/sync_engine.dart
import 'dart:io';

import 'package:path/path.dart' as p;

void main() {
  final src = Directory('../engine');
  final dst = Directory('assets/engine');
  if (!src.existsSync()) {
    stderr.writeln('../engine not found; run from app/');
    exit(1);
  }
  if (dst.existsSync()) dst.deleteSync(recursive: true);
  var count = 0;
  for (final f in src.listSync(recursive: true).whereType<File>()) {
    final out = File(p.join(dst.path, p.relative(f.path, from: src.path)));
    out.parent.createSync(recursive: true);
    f.copySync(out.path);
    count++;
  }
  stdout.writeln('synced $count file(s) into ${dst.path}');
}
