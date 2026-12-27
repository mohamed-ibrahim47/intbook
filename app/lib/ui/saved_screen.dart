import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../core/post.dart';
import 'app_scope.dart';
import 'feed_screen.dart' show EmptyMessage, FeedBand;
import 'post_card.dart';
import 'reel_card.dart';

/// Posts and reels the reader bookmarked (🔖), newest first. Reloads when the library changes.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  Future<List<FeedItem>>? _items;
  AppState? _state;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.of(context);
    if (!identical(s, _state)) {
      _state?.removeListener(_reload);
      _state = s..addListener(_reload);
      _items = s.savedItems();
    }
  }

  void _reload() {
    final next = _state!.savedItems();
    setState(() {
      _items = next;
    });
  }

  @override
  void dispose() {
    _state?.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Saved', style: TextStyle(fontWeight: FontWeight.w800))),
      body: FutureBuilder<List<FeedItem>>(
        future: _items,
        builder: (context, snap) {
          final items = snap.data;
          if (items == null) return const SizedBox();
          if (items.isEmpty) {
            return ListView(children: const [
              EmptyMessage(icon: Icons.bookmark_border, title: 'Nothing saved yet', text: 'Tap 🔖 on a post to keep it here.'),
            ]);
          }
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: items.length,
            separatorBuilder: (_, _) => const FeedBand(),
            itemBuilder: (context, i) => items[i].post.kind == PostKind.reel ? ReelCard(items[i]) : PostCard(items[i]),
          );
        },
      ),
    );
  }
}
