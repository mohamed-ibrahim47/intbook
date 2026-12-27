import 'dart:async';

import 'package:flutter/material.dart';

import 'app/app_state.dart';
import 'app/background.dart';
import 'app/services.dart';
import 'ui/app_scope.dart';
import 'ui/feed_screen.dart';
import 'ui/library_screen.dart';
import 'ui/map_screen.dart';
import 'ui/onboarding.dart';
import 'ui/reels_screen.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(await AppServices.open());
  runApp(IntBookApp(state));
  unawaited(scheduleRefill());
  await state.refresh();
  unawaited(state.startVoice());
  unawaited(state.fill());
}

class IntBookApp extends StatefulWidget {
  const IntBookApp(this.state, {super.key});

  final AppState state;

  @override
  State<IntBookApp> createState() => _IntBookAppState();
}

class _IntBookAppState extends State<IntBookApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Coming back to the app is a natural break: newly due quick checks may join then.
    _lifecycle = AppLifecycleListener(onResume: () => widget.state.resumed());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
        state: widget.state,
        child: ListenableBuilder(
          listenable: widget.state,
          builder: (context, _) => MaterialApp(
          title: 'IntBook',
          debugShowCheckedModeBanner: false,
          theme: intbookTheme(Brightness.light),
          darkTheme: intbookTheme(Brightness.dark),
          // Design §5.8: dark by default; Settings offers light and the phone's setting.
          themeMode: switch (widget.state.themeChoice) {
            ThemeChoice.system => ThemeMode.system,
            ThemeChoice.dark => ThemeMode.dark,
            ThemeChoice.light => ThemeMode.light,
          },
          // Onboarding until finished; nothing (a blank frame) while the first refresh is still loading.
          home: switch (widget.state.onboarded) {
            null => const Scaffold(),
            false => const Onboarding(),
            true => const HomeShell(tabs: [
            FeedScreen(),
            ReelsScreen(),
            MapScreen(),
            LibraryScreen(),
          ]),
          },
        ),
        ),
      );
}
