import 'package:intbook/import/pdf_source.dart';

class FakePdfSource implements PdfSource {
  FakePdfSource(this.pages, {this.labels, this.outlineEntries = const [], this.docTitle});

  final List<String> pages;
  final List<String?>? labels;
  final List<OutlineEntry> outlineEntries;
  final String? docTitle;

  @override
  int get pageCount => pages.length;

  @override
  Future<String> pageText(int index) async => pages[index];

  @override
  Future<String?> pageLabel(int index) async => labels?[index];

  @override
  Future<List<OutlineEntry>> outline() async => outlineEntries;

  @override
  Future<String?> title() async => docTitle;
}
