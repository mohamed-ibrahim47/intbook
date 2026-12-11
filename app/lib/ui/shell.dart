import 'package:flutter/material.dart';

/// Whether the tab holding this widget is the one on screen. Screens use it to stop timers and
/// voices when hidden (the IndexedStack keeps them alive). True when there is no shell above.
class TabActive extends InheritedWidget {
  const TabActive({super.key, required this.active, required super.child});
  final bool active;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<TabActive>()?.active ?? true;

  @override
  bool updateShouldNotify(TabActive old) => old.active != active;
}

/// Bottom tabs (design §5.8): Feed · Reels · Map · Library. Each tab keeps its state.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.tabs, this.initial = 0});

  /// Exactly four screens, in tab order.
  final List<Widget> tabs;
  final int initial;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _index = widget.initial;

  static const _destinations = [
    NavigationDestination(icon: Icon(Icons.view_agenda_outlined), selectedIcon: Icon(Icons.view_agenda), label: 'Feed'),
    NavigationDestination(icon: Icon(Icons.play_circle_outline), selectedIcon: Icon(Icons.play_circle), label: 'Reels'),
    NavigationDestination(icon: Icon(Icons.hub_outlined), selectedIcon: Icon(Icons.hub), label: 'Map'),
    NavigationDestination(icon: Icon(Icons.local_library_outlined), selectedIcon: Icon(Icons.local_library), label: 'Library'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: _index, children: [
          for (var i = 0; i < widget.tabs.length; i++) TabActive(active: i == _index, child: widget.tabs[i]),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: _destinations,
        ),
      );
}
