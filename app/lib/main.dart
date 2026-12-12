import 'dart:async';

import 'package:flutter/material.dart';

import 'app/app_state.dart';
import 'app/background.dart';
import 'app/services.dart';
import 'ui/app_scope.dart';
import 'ui/feed_screen.dart';
import 'ui/library_screen.dart';
import 'ui/map_screen.dart';
import 'ui/reels_screen.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(await AppServices.open());
  runApp(IntBookApp(state));
  unawaited(scheduleRefill());
  await state.refresh();
  unawaited(state.fill());
}

class IntBookApp extends StatelessWidget {
  const IntBookApp(this.state, {super.key});

  final AppState state;

  @override
  Widget build(BuildContext context) => AppScope(
        state: state,
        child: MaterialApp(
          title: 'IntBook',
          debugShowCheckedModeBanner: false,
          theme: intbookTheme(Brightness.light),
          darkTheme: intbookTheme(Brightness.dark),
          themeMode: ThemeMode.dark, // design §5.8: dark by default; Settings (M8) adds the choice
          home: const HomeShell(tabs: [
            FeedScreen(),
            ReelsScreen(),
            MapScreen(),
            LibraryScreen(),
          ]),
        ),
      );
}
