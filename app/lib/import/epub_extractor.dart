import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../core/chapter_names.dart';
import '../core/normalize.dart';
import '../core/text_unit.dart';
import 'extracted_book.dart';

class EpubFormatException implements Exception {
  EpubFormatException(this.message);
  final String message;
  @override
  String toString() => 'Not a readable EPUB: $message';
}

/// EPUB has no fixed pages: each spine document is a chapter, split into one unit per
/// h1–h3 section, labelled `§ chapter › section`.
ExtractedBook extractEpub(Uint8List bytes, {required String bookId}) => _extract(bytes, bookId, null).book;

/// A piece of a section as the book has it: some text, or a picture.
class EpubPart {
  const EpubPart.text(this.text) : image = null;
  const EpubPart.image(Uint8List this.image) : text = '';
  final String text;
  final Uint8List? image;
}

/// Unit [unit] of the book (see [extractEpub]) with its pictures in place.
List<EpubPart> epubSection(Uint8List bytes, int unit) {
  final images = <String>[];
  final (:book, :archive) = _extract(bytes, '', images);
  if (unit < 0 || unit >= book.units.length) return const [];
  final out = <EpubPart>[];
  book.units[unit].text.splitMapJoin(_marker, onMatch: (m) {
    final f = archive.findFile(images[int.parse(m[1]!)]);
    if (f != null) out.add(EpubPart.image(Uint8List.fromList(f.content)));
    return '';
  }, onNonMatch: (t) {
    if (t.trim().isNotEmpty) out.add(EpubPart.text(t.trim()));
    return '';
  });
  return out;
}

/// Where a picture stands in a section's text; only written when pictures are asked for.
final _marker = RegExp('\u0001(\\d+)\u0001');

/// With [images], the units' text holds a [_marker] for each picture and [images] gets their paths. The units are
/// the same either way.
({ExtractedBook book, Archive archive}) _extract(Uint8List bytes, String bookId, List<String>? images) {
  final Archive arc;
  try {
    arc = ZipDecoder().decodeBytes(bytes);
  } catch (e) {
    throw EpubFormatException('not a zip file');
  }
  String read(String name) {
    final f = arc.findFile(name);
    if (f == null) throw EpubFormatException('missing $name');
    return utf8.decode(f.content, allowMalformed: true);
  }

  final XmlDocument container, opf;
  try {
    container = XmlDocument.parse(read('META-INF/container.xml'));
  } on XmlException catch (e) {
    throw EpubFormatException('container.xml: ${e.message}');
  }
  final opfPath = _byLocal(container, 'rootfile').firstOrNull?.getAttribute('full-path');
  if (opfPath == null) throw EpubFormatException('container.xml names no package file');
  try {
    opf = XmlDocument.parse(read(opfPath));
  } on XmlException catch (e) {
    throw EpubFormatException('$opfPath: ${e.message}');
  }
  final opfDir = p.posix.dirname(opfPath);
  String resolve(String href) {
    final clean = Uri.decodeComponent(href.split('#').first);
    return opfDir == '.' ? p.posix.normalize(clean) : p.posix.normalize('$opfDir/$clean');
  }

  final manifest = <String, XmlElement>{
    for (final item in _byLocal(opf, 'item'))
      if (item.getAttribute('id') != null) item.getAttribute('id')!: item,
  };
  final spine = [
    for (final ref in _byLocal(opf, 'itemref'))
      if (manifest[ref.getAttribute('idref')]?.getAttribute('href') case final href?) resolve(href),
  ];
  final tocTitles = _tocTitles(opf, manifest, resolve, read);
  final title = _byLocal(opf, 'title').firstOrNull?.innerText.trim();

  final units = <TextUnit>[];
  final chapters = <Chapter>[];
  for (final path in spine) {
    final file = arc.findFile(path);
    if (file == null) continue;
    final doc = html.parse(utf8.decode(file.content, allowMalformed: true));
    final body = doc.body;
    if (body == null) continue;
    final tocTitle = tocTitles[path];
    final sections = _sections(body, tocTitle, images == null
        ? null
        : (src) {
            images.add(p.posix.normalize(p.posix.join(p.posix.dirname(path), Uri.decodeComponent(src))));
            return '\u0001${images.length - 1}\u0001';
          });
    final firstHeading = sections.map((s) => s.heading).whereType<String>().firstOrNull;
    final names = [?tocTitle, ?sections.firstOrNull?.titleHeading, ?firstHeading];
    final chapterTitle = names.where((n) => !saysNothing(n)).firstOrNull ?? names.firstOrNull ?? 'Chapter ${chapters.length + 1}';
    final kept = sections.where((s) => s.text.replaceAll(_marker, '').trim().isNotEmpty).toList();
    if (kept.isEmpty) continue;
    final index = chapters.length;
    final first = units.length;
    for (final s in kept) {
      units.add(TextUnit(
        bookId: bookId,
        index: units.length,
        chapter: index,
        label: s.heading == null ? '§ $chapterTitle' : '§ $chapterTitle › ${s.heading}',
        text: s.text,
      ));
    }
    chapters.add(Chapter(index: index, title: chapterTitle, firstUnit: first, lastUnit: units.length - 1));
  }
  return (
    archive: arc,
    book: ExtractedBook(
      bookId: bookId,
      title: (title == null || title.isEmpty) ? 'Untitled' : title,
      format: 'epub',
      units: units,
      chapters: chapters,
    ),
  );
}

Map<String, String> _tocTitles(
  XmlDocument opf,
  Map<String, XmlElement> manifest,
  String Function(String) resolve,
  String Function(String) read,
) {
  final out = <String, String>{};
  final nav = manifest.values.where((i) => (i.getAttribute('properties') ?? '').split(' ').contains('nav')).firstOrNull;
  final ncx = manifest.values.where((i) => i.getAttribute('media-type') == 'application/x-dtbncx+xml').firstOrNull;
  try {
    if (nav != null) {
      final navPath = resolve(nav.getAttribute('href')!);
      final navDir = p.posix.dirname(navPath);
      final doc = html.parse(read(navPath));
      for (final a in doc.querySelectorAll('nav a')) {
        final href = a.attributes['href'];
        final t = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (href == null || t.isEmpty) continue;
        final target = p.posix.normalize('$navDir/${Uri.decodeComponent(href.split('#').first)}');
        out.putIfAbsent(target, () => t);
      }
    } else if (ncx != null) {
      final ncxPath = resolve(ncx.getAttribute('href')!);
      final ncxDir = p.posix.dirname(ncxPath);
      final doc = XmlDocument.parse(read(ncxPath));
      for (final point in _byLocal(doc, 'navPoint')) {
        final t = point.childElements.where((e) => e.name.local == 'navLabel').firstOrNull?.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
        final src = point.childElements.where((e) => e.name.local == 'content').firstOrNull?.getAttribute('src');
        if (t == null || t.isEmpty || src == null) continue;
        final target = p.posix.normalize('$ncxDir/${Uri.decodeComponent(src.split('#').first)}');
        out.putIfAbsent(target, () => t);
      }
    }
  } on Object {
    // A broken table of contents only costs us titles; chapters fall back to headings.
  }
  return out;
}

class _Section {
  _Section(this.heading);
  final String? heading;

  /// Set on the leading section when the document opened with a title heading.
  String? titleHeading;
  final buf = StringBuffer();
  String get text => buf.toString().split('\n').map((l) => l.trimRight()).join('\n').trim();
}

const _headings = {'h1', 'h2', 'h3'};
const _blocks = {
  'p', 'div', 'li', 'ul', 'ol', 'br', 'tr', 'table', 'blockquote', 'section', 'article', 'figure', 'figcaption',
  'dt', 'dd', 'dl', 'h4', 'h5', 'h6', 'aside', 'header', 'footer', 'nav',
};

/// Walks the body once: h1–h3 start sections, `pre` keeps its whitespace, other blocks end a line.
/// The first heading, when no text precedes it and it matches the table-of-contents title
/// (or, without one, is an h1), is the chapter's own title and starts nothing.
List<_Section> _sections(dom.Element body, String? tocTitle, String Function(String src)? picture) {
  bool looksLikeTitle(String h, String tag) {
    if (tocTitle == null) return tag == 'h1';
    final a = normalizeForMatch(h), b = normalizeForMatch(tocTitle);
    return a.contains(b) || b.contains(a);
  }

  final sections = [_Section(null)];
  var sawText = false;
  void append(String s) => sections.last.buf.write(s);

  void walk(dom.Node node) {
    if (node is dom.Text) {
      final t = node.text.replaceAll(RegExp(r'\s+'), ' ');
      if (t.trim().isNotEmpty) sawText = true;
      append(t);
      return;
    }
    if (node is! dom.Element) return;
    final tag = node.localName ?? '';
    if (_headings.contains(tag)) {
      final h = node.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (h.isEmpty) return;
      if (!sawText && sections.length == 1 && sections.first.titleHeading == null && looksLikeTitle(h, tag)) {
        sections.first.titleHeading = h;
        return;
      }
      if (sections.first.titleHeading != null && normalizeForMatch(h) == normalizeForMatch(sections.first.titleHeading!)) {
        return;
      }
      sections.add(_Section(h));
      return;
    }
    if (picture != null && (tag == 'img' || tag == 'image')) {
      final src = node.attributes['src'] ?? node.attributes.entries.where((a) => '${a.key}'.endsWith('href')).firstOrNull?.value;
      if (src != null) append('\n${picture(src)}\n');
      return;
    }
    if (tag == 'pre') {
      sawText = sawText || node.text.trim().isNotEmpty;
      append('\n${node.text}\n');
      return;
    }
    for (final c in node.nodes) {
      walk(c);
    }
    if (_blocks.contains(tag)) append('\n');
  }

  walk(body);
  for (final s in sections) {
    final cleaned = s.buf.toString().split('\n').map((l) => l.startsWith(' ') && !l.startsWith('  ') ? l.substring(1) : l);
    s.buf
      ..clear()
      ..write(cleaned.join('\n'));
  }
  return sections;
}

Iterable<XmlElement> _byLocal(XmlNode root, String local) =>
    root.descendants.whereType<XmlElement>().where((e) => e.name.local == local);
