import 'dart:async';

import 'package:flutter/material.dart';

import 'app/app_state.dart';
import 'app/background.dart';
import 'app/services.dart';
import 'ui/app_scope.dart';
import 'ui/feed_screen.dart';
import 'ui/library_screen.dart';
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
            _Soon('Reels', 'Short animated explainers arrive in the next version.'),
            _Soon('Map', 'The concept map and your learning path arrive soon.'),
            LibraryScreen(),
          ]),
        ),
      );
}

/// Placeholder for tabs built in later milestones (M5 Reels, M6 Map).
class _Soon extends StatelessWidget {
  const _Soon(this.title, this.text);
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800))),
        body: Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center))),
      );
}
