import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/reel_player.dart' show readingTime;
import 'app_scope.dart';
import 'picture_card.dart';
import 'post_card.dart' show PostDirection;
import 'post_parts.dart';
import 'post_style.dart';
import 'reels_screen.dart';

/// Plays [item] full screen; the reels after it are a swipe away.
void openReel(BuildContext context, FeedItem item) {
  AppScope.of(context).showReel(item);
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReelsScreen(startId: item.post.id)));
}

/// A reel in the feed: its title on a coloured card with a play button.
class ReelCard extends StatelessWidget {
  const ReelCard(this.item, {super.key});
  final FeedItem item;

  @override
  Widget build(BuildContext context) => PostDirection(
        item.post,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PostHeader(item),
          const SizedBox(height: 10),
          ReelTile(item),
          PostActions(item),
          ThreadLink(item),
        ]),
      );
}

/// The card alone (threads show it without the header).
class ReelTile extends StatelessWidget {
  const ReelTile(this.item, {super.key});
  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final time = item.post.scenes.fold(Duration.zero, (a, s) => a + readingTime(s.narration));
    final length = time.inSeconds < 60 ? '${time.inSeconds} s' : '${time.inMinutes} min ${time.inSeconds % 60} s';
    final about = [item.seen ? 'Watched' : 'Reel', length, if (!AppScope.of(context).reelsMuted) 'with voice'].join(' · ');
    final figure = item.post.picture == null ? null : AppScope.of(context).figureOf(item.post);
    return Semantics(
      button: true,
      label: 'Play the reel',
      child: GestureDetector(
        onTap: () => openReel(context, item),
        child: ColourCard(
          colour: cardIndigo,
          minHeight: 190,
          top: figure == null ? null : IgnorePointer(child: PictureFrame(figure, maxHeight: 240)),
          child: Builder(
            builder: (context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(item.post.title,
                  style: Theme.of(context).textTheme.headlineSmall!.copyWith(fontSize: figure == null ? 26 : 20, height: 1.2, fontWeight: FontWeight.w800)),
              SizedBox(height: figure == null ? 28 : 12),
              Row(children: [
                Expanded(child: Text(about, style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontWeight: FontWeight.w600))),
                Container(
                  width: 60,
                  height: 60,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                  child: const Icon(Icons.play_arrow_rounded, size: 40, color: Color(0xFF1B1D52)),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
