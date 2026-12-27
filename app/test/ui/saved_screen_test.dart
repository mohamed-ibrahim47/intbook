import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/main.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/saved_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import 'feed_screen_test.dart' show item;

class _SavedState extends FakeAppState {
  _SavedState(super.services, this.items);
  final List<FeedItem> items;
  @override
  Future<List<FeedItem>> savedItems() async => items;
}

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices();
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s) => AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: const SavedScreen()));

  testWidgets('lists saved posts, reels as a card that plays', (t) async {
    await t.pumpWidget(app(_SavedState(services, [item(1), item(2, kind: PostKind.reel)])));
    await t.pumpAndSettle();
    expect(find.text('Leaders take every write'), findsNWidgets(2));
    expect(find.textContaining('Reel · '), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('empty: says how to save', (t) async {
    await t.pumpWidget(app(_SavedState(services, const [])));
    await t.pumpAndSettle();
    expect(find.text('Tap 🔖 on a post to keep it here.'), findsOneWidget);
  });

  testWidgets('the feed bookmark icon opens Saved', (t) async {
    await t.pumpWidget(IntBookApp(_SavedState(services, const [])));
    await t.tap(find.byTooltip('Saved'));
    await t.pumpAndSettle();
    expect(find.byType(SavedScreen), findsOneWidget);
  });
}
