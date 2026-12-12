import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/post_card.dart';
import 'package:intbook/ui/quiz_card.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';

const arTitle = 'القائد يستقبل كل عمليات الكتابة';

FeedItem arabic(PostKind kind) => FeedItem(
      post: Post(
        id: 'k:leader#${kind.name}',
        conceptId: 'k:leader',
        bookId: 'k',
        kind: kind,
        language: 'ar',
        source: SourceLabel.book,
        citations: const [Citation(bookId: 'k', unit: 3, quote: 'q')],
        title: arTitle,
        body: 'نسخة واحدة هي **القائد**. يرسل المنتج الكتابة إليه.\n```\nproducer.send(record);\n```',
        quiz: kind == PostKind.quiz
            ? const Quiz(question: 'من يستقبل الكتابة أولاً؟', options: ['التابع', 'القائد'], answer: 1, explanation: 'القائد يكتب أولاً.')
            : null,
        createdAt: DateTime.utc(2026, 12, 12),
      ),
      bookTitle: 'Kafka: The Definitive Guide',
      conceptName: 'Leader',
      pages: 'p. 112',
    );

TextDirection dirOf(WidgetTester t, Finder f) => Directionality.of(t.element(f));

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices();
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(Widget child) =>
      AppScope(state: FakeAppState(services), child: MaterialApp(theme: intbookTheme(Brightness.dark), home: Scaffold(body: SingleChildScrollView(child: child))));

  testWidgets('an Arabic post reads right to left; its code block stays left to right', (t) async {
    await t.pumpWidget(app(PostCard(arabic(PostKind.text))));
    expect(dirOf(t, find.text(arTitle)), TextDirection.rtl);
    expect(dirOf(t, find.textContaining('producer.send')), TextDirection.ltr);
  });

  testWidgets('an English post stays left to right', (t) async {
    final en = arabic(PostKind.text);
    final p = en.post;
    final item = FeedItem(
        post: Post(id: p.id, conceptId: p.conceptId, bookId: p.bookId, kind: p.kind, language: 'en', source: p.source, citations: p.citations, title: 'Leaders', body: 'b', createdAt: p.createdAt),
        bookTitle: en.bookTitle,
        conceptName: en.conceptName,
        pages: en.pages);
    await t.pumpWidget(app(PostCard(item)));
    expect(dirOf(t, find.text('Leaders')), TextDirection.ltr);
  });

  testWidgets('an Arabic quick check reads right to left', (t) async {
    await t.pumpWidget(app(QuizCard(arabic(PostKind.quiz))));
    expect(dirOf(t, find.text('من يستقبل الكتابة أولاً؟')), TextDirection.rtl);
  });
}
