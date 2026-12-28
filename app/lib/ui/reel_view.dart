import 'dart:math';

import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/narrator.dart';
import '../app/reel_player.dart';
import 'app_scope.dart';
import 'diagram_view.dart';
import 'flag_dialog.dart';
import 'picture_card.dart';
import 'voice_settings.dart' show VoiceOffer;

const reelAccent = Color(0xFFFFD166);

String mmss(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// One full-screen reel (design §5.4, mockup post-types.html C). Its [ReelPlayer] plays while
/// [active] and pauses (voice stopped at once) when not; a different post disposes it.
class ReelView extends StatefulWidget {
  const ReelView({super.key, required this.item, required this.active, required this.narrator, required this.onGotIt, this.upNext, this.onClose});

  final FeedItem item;
  final bool active;
  final Narrator narrator;
  final VoidCallback onGotIt;

  /// Set when the reel was opened from a post: shows a close button.
  final VoidCallback? onClose;

  /// The first line of the reel after this one.
  final ({String text, String language})? upNext;

  @override
  State<ReelView> createState() => _ReelViewState();
}

class _ReelViewState extends State<ReelView> {
  ReelPlayer? _player;
  bool? _muted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final muted = AppScope.of(context).reelsMuted;
    _muted = muted;
    _player?.setMuted(muted); // keeps the place (review I-3)
    _sync();
  }

  @override
  void didUpdateWidget(ReelView old) {
    super.didUpdateWidget(old);
    if (old.item.post.id != widget.item.post.id) _stop();
    _sync();
  }

  /// Active → play (creating the player once); inactive → pause, keeping the place, so a pulled-down
  /// shade, another app or another tab resumes the current scene instead of 0:00 (review I-3).
  void _sync() {
    if (widget.active && _player != null) {
      _player!.play();
    } else if (widget.active) {
      final state = AppScope.of(context);
      final id = widget.item.post.id;
      _player = ReelPlayer(
        scenes: widget.item.post.scenes,
        language: widget.item.post.language,
        narrator: widget.narrator,
        muted: _muted ?? false,
        upNext: widget.upNext,
        onSeen: () => state.markSeen(id),
      )..addListener(_onTick);
      _player!.play();
    } else {
      _player?.pause();
    }
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  void _stop() {
    _player?.removeListener(_onTick);
    _player?.dispose();
    _player = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = widget.item.post;
    final player = _player;
    final index = player == null ? 0 : player.scene.clamp(0, p.scenes.isEmpty ? 0 : p.scenes.length - 1);
    final scene = p.scenes.isEmpty ? null : p.scenes[index];
    final rtl = p.language == 'ar';
    final Duration total = player?.total ?? p.scenes.fold<Duration>(Duration.zero, (a, s) => a + readingTime(s.narration));
    final figure = p.picture == null ? null : state.figureOf(p);
    const white70 = TextStyle(color: Colors.white70, fontSize: 12);
    return ColoredBox(
      color: const Color(0xFF11131A),
      child: SafeArea(
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                    value: player?.progress ?? 0, minHeight: 3, color: reelAccent, backgroundColor: const Color(0xFF333333)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 64, 0),
              child: Text(p.title,
                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            Expanded(
              // The book's picture stays while its sentences go by, clear of the buttons on the right.
              child: figure != null ? LayoutBuilder(
                builder: (_, box) => Padding(
                  padding: EdgeInsets.fromLTRB(0, 12, 0, min(170, box.maxHeight * 0.35)),
                  child: Center(child: PictureFrame(figure, maxHeight: max(80, box.maxHeight - 12 - min(170, box.maxHeight * 0.35)))),
                ),
              ) : Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 64, 12),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  transitionBuilder: (child, a) => FadeTransition(
                      opacity: a, child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(a), child: child)),
                  child: KeyedSubtree(
                    key: ValueKey('${p.id}#$index'),
                    child: Center(
                      child: scene?.diagram != null
                          ? Theme(data: ThemeData.dark(), child: DiagramView(scene!.diagram!, height: 280))
                          : const Icon(Icons.auto_stories_outlined, size: 64, color: Colors.white24),
                    ),
                  ),
                ),
              ),
            ),
            if (scene != null)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 64, 0),
                padding: const EdgeInsets.all(10),
                constraints: const BoxConstraints(maxHeight: 180),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: SingleChildScrollView(
                  child: Directionality(
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: Text(scene.caption, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.35)),
                  ),
                ),
              ),
            const VoiceOffer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Text(
                '${(_muted ?? false) ? '🔇 muted' : state.voice.active ? '🔊 natural voice' : '🔊 phone voice'} · 📖 ${widget.item.bookTitle}'
                '${p.picture != null ? ' · ${placeOfPicture(widget.item)}' : widget.item.pages.isEmpty ? '' : ', ${widget.item.pages}'} · ${mmss(player?.elapsed ?? Duration.zero)} / ${mmss(total)}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: white70,
              ),
            ),
          ]),
          if (widget.onClose != null)
            Positioned(
              right: 6,
              top: 16,
              child: IconButton(tooltip: 'Close', onPressed: widget.onClose, icon: const Icon(Icons.close, color: Colors.white, size: 26)),
            ),
          Positioned(
            right: 6,
            bottom: 110,
            child: Column(children: [
              _Side(icon: widget.item.gotIt ? Icons.check_circle : Icons.check, label: 'got it', tooltip: 'Got it', onTap: widget.onGotIt),
              _Side(
                icon: widget.item.saved ? Icons.bookmark : Icons.bookmark_border,
                label: 'save',
                tooltip: 'Save',
                onTap: () => state.toggleSave(p.id),
              ),
              if (p.picture != null)
                _Side(icon: Icons.visibility_off_outlined, label: 'hide', tooltip: 'Hide this picture', onTap: () => state.hidePicture(p.id))
              else
                _Side(icon: Icons.report_outlined, label: 'wrong', tooltip: 'This is wrong', onTap: () => showFlagDialog(context, p.id)),
              _Side(
                icon: (_muted ?? false) ? Icons.volume_off : Icons.volume_up,
                label: (_muted ?? false) ? 'muted' : 'sound',
                tooltip: (_muted ?? false) ? 'Unmute' : 'Mute',
                onTap: () => state.setReelsMuted(!(_muted ?? false)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.icon, required this.label, required this.tooltip, required this.onTap});
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(children: [
          IconButton(tooltip: tooltip, onPressed: onTap, icon: Icon(icon, color: Colors.white, size: 26)),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
        ]),
      );
}
