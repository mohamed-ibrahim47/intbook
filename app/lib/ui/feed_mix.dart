/// What one place in the feed holds. For a strip, [id] is the topic's key.
enum SlotKind { post, check, reel, picture, strip }

class FeedSlot {
  const FeedSlot(this.kind, this.id);
  final SlotKind kind;
  final String id;

  @override
  bool operator ==(Object other) => other is FeedSlot && other.kind == kind && other.id == id;
  @override
  int get hashCode => Object.hash(kind, id);
  @override
  String toString() => '${kind.name} $id';
}

/// Posts between two reels, between two checks, between two pictures, and between two progress strips.
const reelGap = 3, checkGap = 3, pictureGap = 2, stripGap = 6;

/// The order of the mixed feed. It remembers where everything went: something new only ever joins below
/// the last place the reader has reached, so what is on screen never moves.
class FeedMix {
  final _slots = <FeedSlot>[];
  int _built = -1;

  /// Forgets the order (a pull, with the reader back at the top).
  void reset() {
    _slots.clear();
    _built = -1;
  }

  /// The place at [index] has been drawn.
  void built(int index) {
    if (index > _built) _built = index;
  }

  bool _has(SlotKind kind, String id) => _slots.contains(FeedSlot(kind, id));

  void _insert(int at, FeedSlot slot) {
    _slots.insert(at, slot);
    if (at <= _built) _built++;
  }

  /// [posts], [checks] and [reels] are what may be shown, in order; a reel is given a place only while it is in
  /// [newReels] (not watched yet). [topicOf] names the topic of a post, or null; [ideaOf] the idea of a post or a
  /// picture, so that a picture never comes before its lesson.
  List<FeedSlot> arrange({
    required List<String> posts,
    List<String> checks = const [],
    List<String> reels = const [],
    Set<String>? newReels,
    List<String> pictures = const [],
    String? Function(String id)? ideaOf,
    String? Function(String postId)? topicOf,
  }) {
    final alive = {
      SlotKind.post: posts.toSet(),
      SlotKind.check: checks.toSet(),
      SlotKind.reel: reels.toSet(),
      SlotKind.picture: pictures.toSet(),
    };
    for (var i = _slots.length - 1; i >= 0; i--) {
      final ids = alive[_slots[i].kind];
      if (ids == null || ids.contains(_slots[i].id)) continue;
      _slots.removeAt(i);
      if (i <= _built) _built--;
    }
    // Pictures that only wait at the end are laid out anew: they may fit between new posts.
    while (_slots.isNotEmpty && _slots.last.kind == SlotKind.picture && _slots.length - 1 > _built) {
      _slots.removeLast();
    }
    _posts(posts);
    _checks(checks);
    _reels([for (final r in reels) if ((newReels?.contains(r) ?? true) && !_has(SlotKind.reel, r)) r]);
    _pictures([for (final p in pictures) if (!_has(SlotKind.picture, p)) p], ideaOf ?? (_) => null);
    if (topicOf != null) _strips(topicOf);
    return List.unmodifiable(_slots);
  }

  /// New posts go to the end; one that stands before a post already shown (a rewrite) goes right there.
  void _posts(List<String> posts) {
    final placed = {for (final s in _slots) if (s.kind == SlotKind.post) s.id};
    final last = posts.lastIndexWhere(placed.contains);
    for (final (i, id) in posts.indexed) {
      if (placed.contains(id)) continue;
      final slot = FeedSlot(SlotKind.post, id);
      if (i > last) {
        _slots.add(slot);
      } else {
        _insert(i == 0 ? 0 : _slots.indexOf(FeedSlot(SlotKind.post, posts[i - 1])) + 1, slot);
      }
    }
  }

  void _checks(List<String> checks) {
    var at = _built < 0 ? 1 : _built + 1;
    for (final id in checks) {
      if (_has(SlotKind.check, id)) continue;
      if (at > _slots.length) at = _slots.length;
      _insert(at, FeedSlot(SlotKind.check, id));
      at += checkGap + 1;
    }
  }

  void _reels(List<String> waiting) {
    var next = 0;
    var since = reelGap - 1; // the first reel comes after the first post
    for (var i = 0; i < _slots.length && next < waiting.length; i++) {
      if (_slots[i].kind == SlotKind.post) since++;
      if (_slots[i].kind == SlotKind.reel) since = 0;
      if (since < reelGap || i + 1 <= _built) continue;
      _insert(++i, FeedSlot(SlotKind.reel, waiting[next++]));
      since = 0;
    }
    // Nothing else to read: the reels are the feed.
    if (!_slots.any((s) => s.kind == SlotKind.post)) {
      _slots.addAll([for (final id in waiting.skip(next)) FeedSlot(SlotKind.reel, id)]);
    }
  }

  void _pictures(List<String> waiting, String? Function(String id) ideaOf) {
    // Ideas whose lesson is still to come, seen from the place we are at.
    final below = <String?>[for (final s in _slots) if (s.kind == SlotKind.post) ideaOf(s.id)];
    final above = <String?>[];
    var since = 0;
    for (var i = 0; i < _slots.length && waiting.isNotEmpty; i++) {
      if (_slots[i].kind == SlotKind.picture) since = 0;
      if (_slots[i].kind != SlotKind.post) continue;
      since++;
      above.add(below.removeAt(0));
      if (since < pictureGap || i + 1 <= _built || (i + 1 < _slots.length && _slots[i + 1].kind != SlotKind.post)) continue;
      final free = [for (final p in waiting) if (!below.contains(ideaOf(p))) p];
      if (free.isEmpty) continue;
      final near = above.reversed.take(3).toList();
      final pick = near.map((idea) => free.where((p) => idea != null && ideaOf(p) == idea).firstOrNull).nonNulls.firstOrNull ?? free.first;
      waiting.remove(pick);
      _insert(++i, FeedSlot(SlotKind.picture, pick));
      since = 0;
    }
    _slots.addAll([for (final p in waiting) FeedSlot(SlotKind.picture, p)]);
  }

  void _strips(String? Function(String postId) topicOf) {
    var since = 0;
    for (var i = 0; i < _slots.length; i++) {
      if (_slots[i].kind == SlotKind.strip) since = 0;
      if (_slots[i].kind != SlotKind.post) continue;
      since++;
      if (since < stripGap || i + 1 <= _built) continue;
      final topic = topicOf(_slots[i].id);
      if (topic == null || _has(SlotKind.strip, topic)) continue;
      _insert(++i, FeedSlot(SlotKind.strip, topic));
      since = 0;
    }
  }
}
