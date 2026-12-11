import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/main.dart';
import 'package:intbook/ui/post_card.dart';
import 'package:intbook/ui/shell.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import 'feed_screen_test.dart' show item, t0;

class _Probe extends StatelessWidget {
  const _Probe(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => Text('$name ${TabActive.of(context) ? 'on' : 'off'}');
}

void main() {
  testWidgets('TabActive is true only in the selected tab and follows taps', (t) async {
    await t.pumpWidget(MaterialApp(
        theme: intbookTheme(Brightness.dark),
        home: const HomeShell(tabs: [_Probe('feed'), _Probe('reels'), _Probe('map'), _Probe('library')])));
    expect(find.text('feed on', skipOffstage: false), findsOneWidget);
    expect(find.text('reels off', skipOffstage: false), findsOneWidget);
    await t.tap(find.text('Reels'));
    await t.pumpAndSettle();
    expect(find.text('feed off', skipOffstage: false), findsOneWidget);
    expect(find.text('reels on', skipOffstage: false), findsOneWidget);
  });

  testWidgets('outside a shell TabActive is true', (t) async {
    await t.pumpWidget(const MaterialApp(home: _Probe('alone')));
    expect(find.text('alone on'), findsOneWidget);
  });

  testWidgets('SeenTracker: a card still painted but in an inactive tab is not marked', (t) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    var seen = 0;
    final active = ValueNotifier(true);
    await t.pumpWidget(MaterialApp(
        home: ValueListenableBuilder<bool>(
            valueListenable: active,
            builder: (_, on, _) => TabActive(
                active: on, child: SeenTracker(id: 'x', onSeen: () => seen++, child: const SizedBox(width: 200, height: 200))))));
    await t.pump(const Duration(seconds: 1));
    active.value = false;
    await t.pump();
    await t.pump(const Duration(seconds: 5));
    expect(seen, 0);
    active.value = true;
    await t.pump();
    await t.pump(const Duration(seconds: 4));
    expect(seen, 1);
  });

  group('feed seen timer', () {
    late AppServices services;
    setUp(() async {
      services = await testServices(now: () => t0);
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
    });
    tearDown(() => services.repo.db.close());

    testWidgets('a card is not marked seen while another tab is open', (t) async {
      final s = FakeAppState(services, feed: [item(1)]);
      await t.pumpWidget(IntBookApp(s));
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('Library'));
      await t.pump(); // the tab switch's frame (pump(d) moves the clock before building)
      await t.pump(const Duration(seconds: 5));
      expect(s.calls, isNot(contains('seen p1')));
    });

    testWidgets('a card is not marked seen while the app is in the background', (t) async {
      final s = FakeAppState(services, feed: [item(1)]);
      await t.pumpWidget(IntBookApp(s));
      await t.pump(const Duration(seconds: 1));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 5));
      expect(s.calls, isNot(contains('seen p1')));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(seconds: 4));
      expect(s.calls, contains('seen p1'));
    });
  });
}
