import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Builds a minimal valid EPUB in memory. Titles go into nav.xhtml, or toc.ncx when [useNcx].
Uint8List buildEpub({
  required String title,
  required List<(String chapterTitle, String xhtmlBody)> chapters,
  bool useNcx = false,
  Map<String, List<int>> images = const {},
}) {
  final arc = Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    arc.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('mimetype', 'application/epub+zip');
  add('META-INF/container.xml', '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>''');
  final items = StringBuffer(), spine = StringBuffer(), navLinks = StringBuffer(), ncxPoints = StringBuffer();
  for (var i = 0; i < chapters.length; i++) {
    final (ct, body) = chapters[i];
    final href = 'text/ch${i + 1}.xhtml';
    items.writeln('<item id="c${i + 1}" href="$href" media-type="application/xhtml+xml"/>');
    spine.writeln('<itemref idref="c${i + 1}"/>');
    navLinks.writeln('<li><a href="$href">$ct</a></li>');
    ncxPoints.writeln('<navPoint id="n${i + 1}"><navLabel><text>$ct</text></navLabel><content src="$href#start"/></navPoint>');
    add('OEBPS/$href', '<?xml version="1.0" encoding="utf-8"?>\n'
        '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title></head><body>$body</body></html>');
  }
  if (useNcx) {
    items.writeln('<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>');
    add('OEBPS/toc.ncx', '<?xml version="1.0"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">'
        '<navMap>$ncxPoints</navMap></ncx>');
  } else {
    items.writeln('<item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>');
    add('OEBPS/nav.xhtml', '<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml" '
        'xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol>$navLinks</ol></nav></body></html>');
  }
  images.forEach((name, bytes) => arc.addFile(ArchiveFile('OEBPS/$name', bytes.length, bytes)));
  add('OEBPS/content.opf', '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>$title</dc:title></metadata>
  <manifest>$items</manifest>
  <spine${useNcx ? ' toc="ncx"' : ''}>$spine</spine>
</package>''');
  return Uint8List.fromList(ZipEncoder().encode(arc));
}
