import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/ui/logo.dart';
import 'package:intbook/ui/shell.dart';
import 'package:intbook/ui/theme.dart';

Widget app(Widget home, {Brightness b = Brightness.dark}) => MaterialApp(theme: intbookTheme(b), home: home);

HomeShell shell() => const HomeShell(tabs: [Text('feed body'), Text('reels body'), Text('map body'), Text('library body')]);

void main() {
  testWidgets('four tabs in order: Feed, Reels, Map, Library', (t) async {
    await t.pumpWidget(app(shell()));
    final labels = t.widgetList<NavigationDestination>(find.byType(NavigationDestination)).map((d) => d.label).toList();
    expect(labels, ['Feed', 'Reels', 'Map', 'Library']);
  });

  testWidgets('tapping a tab switches the body', (t) async {
    await t.pumpWidget(app(shell()));
    expect(find.text('feed body'), findsOneWidget);
    await t.tap(find.text('Library'));
    await t.pumpAndSettle();
    final stack = t.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, 3);
  });

  test('dark theme is pure black with white text and the teal accent', () {
    expect(accentDark, const Color(0xFF2DD4BF));
    expect(accentLight, const Color(0xFF0E9384));
    final d = intbookTheme(Brightness.dark);
    expect(d.scaffoldBackgroundColor, const Color(0xFF000000));
    expect(d.colorScheme.onSurface, const Color(0xFFFFFFFF));
    expect(d.colorScheme.primary, accentDark);
    final l = intbookTheme(Brightness.light);
    expect(l.scaffoldBackgroundColor, const Color(0xFFFFFFFF));
    expect(l.colorScheme.primary, accentLight);
  });

  test('text on the accent is dark on bright teal and white on deep teal', () {
    expect(intbookTheme(Brightness.dark).colorScheme.onPrimary, const Color(0xFF04201C));
    expect(intbookTheme(Brightness.light).colorScheme.onPrimary, const Color(0xFFFFFFFF));
  });

  test('errors are red again, far from the teal accent', () {
    for (final b in Brightness.values) {
      final c = intbookTheme(b).colorScheme;
      expect(c.error, const Color(0xFFE5484D));
      expect(c.onError, const Color(0xFFFFFFFF));
    }
  });

  testWidgets('logo golden', (t) async {
    await t.pumpWidget(const Center(child: RepaintBoundary(child: IntBookLogo(size: 240))));
    await expectLater(find.byType(IntBookLogo), matchesGoldenFile('goldens/logo.png'));
  });

  for (final b in Brightness.values) {
    testWidgets('shell golden ${b.name}', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(shell(), b: b));
      await expectLater(find.byType(HomeShell), matchesGoldenFile('goldens/shell_${b.name}.png'));
    });
  }
}
