// Copies ../engine (the single source of prompts and schemas) into assets/engine and into
// ../library-template/engine, then bundles ../library-template as assets/library_template.json
// (path → text; one asset, so the template's dot-folders like .claude survive bundling).
// Run from app/: dart run tool/sync_engine.dart
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

int copyTree(Directory src, Directory dst) {
  if (dst.existsSync()) dst.deleteSync(recursive: true);
  var count = 0;
  for (final f in src.listSync(recursive: true).whereType<File>()) {
    final out = File(p.join(dst.path, p.relative(f.path, from: src.path)));
    out.parent.createSync(recursive: true);
    f.copySync(out.path);
    count++;
  }
  return count;
}

void main() {
  final src = Directory('../engine');
  final template = Directory('../library-template');
  if (!src.existsSync() || !template.existsSync()) {
    stderr.writeln('../engine or ../library-template not found; run from app/');
    exit(1);
  }
  final n = copyTree(src, Directory('assets/engine'));
  copyTree(src, Directory(p.join(template.path, 'engine')));

  final files = {
    for (final f in template.listSync(recursive: true).whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path)))
      p.relative(f.path, from: template.path).replaceAll(r'\', '/'): f.readAsStringSync()
  };
  File('assets/library_template.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(files));
  stdout.writeln('synced $n engine file(s); bundled ${files.length} template file(s)');
}
