import 'package:flutter/material.dart';

import '../app/narrator.dart';
import 'app_scope.dart';
import 'feed_screen.dart' show EmptyMessage, emptyReason;
import 'reel_view.dart';
import 'shell.dart';

/// The Reels tab: a vertical pager of reels; swipe up for the next. Only the reel on screen, in the
/// open tab, with the app in front, plays.
class ReelsScreen extends StatefulWidget {
  const ReelsScreen({super.key, this.narrator});

  /// The phone's TTS by default; tests pass a scripted one.
  final Narrator? narrator;

  @override
  State<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends State<ReelsScreen> with WidgetsBindingObserver {
  final _pages = PageController();
  int _page = 0;
  bool _resumed = true;
  late final Narrator _narrator = widget.narrator ?? FlutterTtsNarrator();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = WidgetsBinding.instance.lifecycleState;
    _resumed = s == null || s == AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      setState(() => _resumed = state == AppLifecycleState.resumed);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final reels = state.reels;
    final tabActive = TabActive.of(context);
    if (reels.isEmpty) {
      final (icon, _, text) = emptyReason(state);
      return Scaffold(
        appBar: AppBar(title: const Text('Reels', style: TextStyle(fontWeight: FontWeight.w800))),
        body: ListView(children: [EmptyMessage(icon: icon, title: 'No reels yet', text: text)]),
      );
    }
    final page = _page.clamp(0, reels.length - 1);
    return Scaffold(
      backgroundColor: const Color(0xFF11131A),
      body: PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        itemCount: reels.length,
        onPageChanged: (i) => setState(() => _page = i),
        itemBuilder: (context, i) => ReelView(
          key: ValueKey(reels[i].post.id),
          item: reels[i],
          active: tabActive && _resumed && i == page,
          narrator: _narrator,
          onGotIt: () {
            state.markSeen(reels[i].post.id);
            if (i + 1 < reels.length) {
              _pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
            }
          },
        ),
      ),
    );
  }
}
