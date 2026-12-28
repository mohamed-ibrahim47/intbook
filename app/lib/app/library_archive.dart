import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../data/repository.dart';

/// Moving a library to another phone (design §5.9): one zip with every table's rows and the book
/// files. API keys are never in it: they live only in secure storage, never in the database.
///
/// Zipping and unzipping run on a background isolate so the screen keeps drawing. The whole archive
/// is still held in memory (known limit: see PROGRESS.md).
const archiveFormat = 'intbook-library';
const archiveSchemaVersion = 1;

/// Settings that belong to this phone's running state, not to the library.
const _phoneOnlySettings = {'fill_lock', 'voice.wanted'};

class ArchiveError implements Exception {
  ArchiveError(this.message);
  final String message;
  @override
  String toString() => 'ArchiveError($message)';
}

const _notALibrary = 'This file is not an IntBook library.';
const _newer = 'This library comes from a newer IntBook. Update the app first.';

/// Tables in creation order: parents before children (foreign keys are on).
Future<List<String>> _tables(Repository repo) async => [
      for (final r in await repo.db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata' ORDER BY rowid"))
        r['name'] as String
    ];

/// Every row of every table, read in one transaction so the snapshot is consistent while a fill
/// writes, plus each book's file.
Future<Uint8List> exportArchive(Repository repo, {DateTime? now}) async {
  final tables = await _tables(repo);
  final data = <String, List<Map<String, Object?>>>{};
  await repo.db.transaction((tx) async {
    for (final t in tables) {
      final rows = await tx.query(t);
      data[t] = [
        for (final r in rows)
          if (!(t == 'settings' && _phoneOnlySettings.contains(r['key']))) Map.of(r)
      ];
    }
  });
  final manifest = {
    'format': archiveFormat,
    'schemaVersion': archiveSchemaVersion,
    'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
  };
  final books = [
    for (final b in data['books'] ?? const <Map<String, Object?>>[])
      if (b['file_path'] is String) b['file_path'] as String
  ];
  return Isolate.run(() => _encode(manifest, data, books));
}

Uint8List _encode(Map<String, Object?> manifest, Map<String, Object?> data, List<String> bookPaths) {
  final zip = Archive();
  void add(String name, List<int> bytes) => zip.addFile(ArchiveFile.bytes(name, bytes));
  add('manifest.json', utf8.encode(jsonEncode(manifest)));
  add('data.json', utf8.encode(jsonEncode(data)));
  for (final path in bookPaths) {
    final f = File(path);
    if (f.existsSync()) add('books/${p.basename(path)}', f.readAsBytesSync());
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(zip));
}

/// What a checked archive holds, or the reader-facing reason it was refused.
typedef _Decoded = ({String? error, Map<String, Object?> data, Map<String, Uint8List> files});

_Decoded _decode(List<int> bytes) {
  _Decoded fail(String m) => (error: m, data: const {}, files: const {});
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } on Object {
    return fail(_notALibrary);
  }
  Map<String, Object?>? json(String name) {
    final f = zip.findFile(name);
    if (f == null) return null;
    try {
      return (jsonDecode(utf8.decode(f.content as List<int>)) as Map).cast<String, Object?>();
    } on Object {
      return null;
    }
  }

  final manifest = json('manifest.json');
  if (manifest == null || manifest['format'] != archiveFormat) return fail(_notALibrary);
  final version = manifest['schemaVersion'];
  if (version is! int) return fail(_notALibrary);
  if (version > archiveSchemaVersion) return fail(_newer);
  final data = json('data.json');
  if (data == null) return fail(_notALibrary);

  final files = <String, Uint8List>{};
  for (final f in zip.files) {
    if (!f.isFile || !f.name.startsWith('books/')) continue;
    final name = f.name.substring('books/'.length);
    // Only a plain file name: nothing that could land outside the books folder.
    if (name.isEmpty || name != p.basename(name) || name.contains('..') || name.contains(r'\')) return fail(_notALibrary);
    files[name] = Uint8List.fromList(f.content as List<int>);
  }
  return (error: null, data: data, files: files);
}

final _bookId = RegExp(r'^[A-Za-z0-9_-]+$');

/// Replaces this library with the archive's. Everything is checked before anything changes; on any
/// problem an [ArchiveError] is thrown and the current library stays as it was.
Future<void> importArchive(Repository repo, Directory booksDir, List<int> bytes) async {
  // 1. Read and check (unzipping off the UI isolate).
  final decoded = await Isolate.run(() => _decode(bytes));
  if (decoded.error != null) throw ArchiveError(decoded.error!);
  final data = decoded.data, files = decoded.files;

  final tables = await _tables(repo);
  final columns = {
    for (final t in tables) t: {for (final c in await repo.db.rawQuery('PRAGMA table_info($t)')) c['name'] as String}
  };
  if (data['books'] is! List) throw ArchiveError(_notALibrary);
  for (final e in data.entries) {
    final cols = columns[e.key];
    if (cols == null || e.value is! List) throw ArchiveError(_notALibrary);
    for (final r in e.value as List) {
      if (r is! Map || r.keys.any((k) => !cols.contains(k))) throw ArchiveError(_notALibrary);
    }
  }
  // The app's own ids are hex digits, and they become part of file names.
  for (final b in data['books'] as List) {
    final id = (b as Map)['id'];
    if (id is! String || !_bookId.hasMatch(id)) throw ArchiveError(_notALibrary);
  }

  // 2. Replace. Book files first (new names only touched), then the rows in one transaction.
  final written = <File>[];
  try {
    for (final e in files.entries) {
      final f = File(p.join(booksDir.path, e.key));
      if (!f.existsSync()) written.add(f);
      f.writeAsBytesSync(e.value);
    }
    await repo.db.transaction((tx) async {
      for (final t in tables.reversed) {
        await tx.delete(t);
      }
      for (final t in tables) {
        final batch = tx.batch();
        for (final r in (data[t] as List?) ?? const []) {
          final row = (r as Map).cast<String, Object?>();
          if (t == 'books' && row['file_path'] is String) row['file_path'] = p.join(booksDir.path, p.basename(row['file_path'] as String));
          if (t == 'settings' && _phoneOnlySettings.contains(row['key'])) continue;
          batch.insert(t, row);
        }
        await batch.commit(noResult: true);
      }
    });
  } on Object {
    for (final f in written) {
      try {
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException {
        // Best effort: a leftover file is harmless.
      }
    }
    throw ArchiveError(_notALibrary);
  }

  // 3. Book files the new library doesn't use are removed, best effort: the import has happened.
  final keep = files.keys.toSet();
  for (final f in booksDir.listSync().whereType<File>()) {
    if (keep.contains(p.basename(f.path))) continue;
    try {
      f.deleteSync();
    } on FileSystemException {
      // Left for the next import; it belongs to no book.
    }
  }
}
