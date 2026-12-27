import 'package:flutter/material.dart';

import '../app/narrator.dart';
import 'app_scope.dart';
import 'feed_screen.dart' show FeedTail, WaitingList, hasFeedTail;
import 'reel_view.dart';
import 'shell.dart';
import 'theme.dart';

/// The Reels tab: a vertical pager of reels; swipe up for the next. Only the reel on screen, in the
/// open tab, with the app in front, plays.
class ReelsScreen extends StatefulWidget {
  const ReelsScreen({super.key, this.narrator, this.startId});

  /// Opened from a post: starts at this reel, with a close button.
  final String? startId;

  /// The app's narrator by default; tests pass a scripted one.
  final Narrator? narrator;

  @override
  State<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends State<ReelsScreen> with WidgetsBindingObserver {
  late int _page = _first();
  late final _pages = PageController(initialPage: _page);
  bool _resumed = true;
  late final Narrator _narrator = widget.narrator ?? AppScope.of(context).narrator;

  int _first() {
    final i = widget.startId == null ? 0 : AppScope.of(context).reels.indexWhere((r) => r.post.id == widget.startId);
    return i < 0 ? 0 : i;
  }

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
      return Scaffold(
        appBar: AppBar(title: const Text('Reels', style: TextStyle(fontWeight: FontWeight.w800))),
        body: RefreshIndicator(onRefresh: state.pull, child: const WaitingList(title: 'No reels yet')),
      );
    }
    // After the last reel: more is on the way, or why not. A new reel takes that page's place.
    final count = reels.length + (hasFeedTail(state) ? 1 : 0);
    final page = _page.clamp(0, count - 1);
    return Scaffold(
      backgroundColor: const Color(0xFF11131A),
      body: PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        itemCount: count,
        onPageChanged: (i) {
          setState(() => _page = i);
          if (i >= reels.length - 2) state.nearEnd(reels: true);
        },
        itemBuilder: (context, i) => i >= reels.length ? const Center(child: _ReelTail()) : ReelView(
          key: ValueKey(reels[i].post.id),
          item: reels[i],
          active: tabActive && _resumed && i == page,
          narrator: _narrator,
          upNext: i + 1 < reels.length && reels[i + 1].post.scenes.isNotEmpty
              ? (text: reels[i + 1].post.scenes.first.narration, language: reels[i + 1].post.language)
              : null,
          onClose: widget.startId == null ? null : () => Navigator.of(context).pop(),
          onGotIt: () {
            state.setGotIt(reels[i].post.id, true);
            if (i + 1 < count) {
              _pages.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
            }
          },
        ),
      ),
    );
  }
}

/// The feed's end message on the reels' always-dark background.
class _ReelTail extends StatelessWidget {
  const _ReelTail();

  @override
  Widget build(BuildContext context) => Theme(data: intbookTheme(Brightness.dark), child: const FeedTail());
}
