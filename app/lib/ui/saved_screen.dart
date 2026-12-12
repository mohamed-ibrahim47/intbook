import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../core/post.dart';
import 'app_scope.dart';
import 'feed_screen.dart' show EmptyMessage;
import 'post_card.dart';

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
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) => items[i].post.kind == PostKind.reel ? _SavedReel(items[i]) : PostCard(items[i]),
          );
        },
      ),
    );
  }
}

/// Reels play in the Reels tab; here they are a title card with the scenes' captions.
class _SavedReel extends StatelessWidget {
  const _SavedReel(this.item);
  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = item.post;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(item.conceptName.toUpperCase(),
                  style: theme.textTheme.labelSmall!.copyWith(color: theme.colorScheme.onSurfaceVariant, letterSpacing: 0.8)),
            ),
            Text('REEL', style: theme.textTheme.labelSmall!.copyWith(color: theme.colorScheme.primary)),
          ]),
          const SizedBox(height: 6),
          Text(p.title, style: theme.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final s in p.scenes) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text('• ${s.caption}')),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('📖 ${item.bookTitle}', style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant))),
            IconButton(tooltip: 'Remove from saved', icon: const Icon(Icons.bookmark), onPressed: () => AppScope.of(context).toggleSave(p.id)),
          ]),
        ]),
      ),
    );
  }
}
