import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../data/repository.dart';
import '../core/chapter_names.dart';
import '../import/epub_extractor.dart';
import '../import/extracted_book.dart';
import '../import/pdf_extractor.dart';
import '../import/pdf_source.dart';

/// A book that could not be added; [message] is shown to the reader as is.
class ImportError implements Exception {
  ImportError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Adds a PDF or EPUB (design §5.3.1): extract first, and only when that worked copy the file
/// into the app's books folder under its hash id and save it. A failed import stores nothing.
class BookImporter {
  BookImporter({required this.repo, required this.booksDir, Future<ExtractedBook> Function(String path, String bookId)? extract})
      : _extract = extract ?? _defaultExtract;

  final Repository repo;
  final Directory booksDir;
  final Future<ExtractedBook> Function(String path, String bookId) _extract;

  Future<String> importFile(String path) async {
    final ext = p.extension(path).toLowerCase();
    if (ext != '.pdf' && ext != '.epub') throw ImportError('IntBook reads PDF and EPUB files.');
    final Uint8List bytes;
    try {
      bytes = await File(path).readAsBytes();
    } on FileSystemException {
      throw ImportError('This file could not be opened.');
    }
    final id = sha256.convert(bytes).toString().substring(0, 16);
    if ((await repo.books()).any((b) => b.id == id)) throw ImportError('This book is already in your library.');

    final ExtractedBook book;
    try {
      book = await _extract(path, id);
    } on ImageOnlyPdfException {
      throw ImportError("This PDF has no text layer (it's scanned page images). IntBook needs a PDF with selectable text.");
    } on EpubFormatException {
      throw ImportError('This EPUB could not be read.');
    } on Object {
      throw ImportError('This file could not be read.');
    }
    if (book.units.isEmpty || book.units.every((u) => u.text.trim().isEmpty)) {
      throw ImportError('This book has no text IntBook can read.');
    }

    final dest = File(p.join(booksDir.path, '$id$ext'));
    try {
      await File(path).copy(dest.path);
      await repo.saveBook(book, filePath: dest.path);
    } on Object {
      try {
        if (dest.existsSync()) dest.deleteSync();
      } on FileSystemException {
        // best effort
      }
      throw ImportError('This book could not be saved. Is the phone low on storage?');
    }
    return id;
  }
}

Future<ExtractedBook> _defaultExtract(String path, String bookId) async {
  final title = p.basenameWithoutExtension(path);
  if (p.extension(path).toLowerCase() == '.epub') {
    final b = extractEpub(await File(path).readAsBytes(), bookId: bookId);
    return saysNothing(b.title)
        ? ExtractedBook(bookId: bookId, title: title, format: 'epub', units: b.units, chapters: b.chapters)
        : b;
  }
  final src = await PdfrxSource.open(path);
  try {
    return await extractPdf(src, bookId: bookId, fallbackTitle: title);
  } finally {
    await src.close();
  }
}
