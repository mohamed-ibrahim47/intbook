import 'package:flutter/material.dart';

import 'app_scope.dart';

/// "⚠ This is wrong": asks what is wrong, then saves the note and rewrites the post (posts and reels).
Future<void> showFlagDialog(BuildContext context, String postId) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final note = await showDialog<String>(context: context, builder: (_) => const _FlagDialog());
  if (note == null || note.trim().isEmpty) return;
  // A rewrite takes a few seconds: say so, then show how it went.
  // Long enough to outlast the rewrite (often 10-30 s); hidden as soon as the result arrives.
  if (state.hasProvider) messenger?.showSnackBar(const SnackBar(content: Text('Rewriting from the book…'), duration: Duration(minutes: 2)));
  final result = await state.flag(postId, note.trim());
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(result)));
}

/// Owns its text controller, so it outlives the dialog's closing animation.
class _FlagDialog extends StatefulWidget {
  const _FlagDialog();

  @override
  State<_FlagDialog> createState() => _FlagDialogState();
}

class _FlagDialogState extends State<_FlagDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text("What's wrong?"),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'For example: the quote is not on that page'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _controller.text), child: const Text('Send')),
        ],
      );
}
