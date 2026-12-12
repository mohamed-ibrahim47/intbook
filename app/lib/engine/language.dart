import '../data/repository.dart';

/// Post language (design §2): English by default, or Arabic. Posts only; the app's own text stays
/// English. A change applies to new posts only.
Future<String> postLanguage(Repository repo) async => await repo.setting('language') == 'ar' ? 'ar' : 'en';

/// First line of every writer request.
String languageLine(String language) => language == 'ar'
    ? 'LANGUAGE: Arabic — write all reader-facing text in Arabic; keep code, identifiers and technical terms in '
        'English; quotes stay verbatim from the book.\n'
    : 'LANGUAGE: English\n';
