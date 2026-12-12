import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../sync/github.dart';
import 'app_scope.dart';
import 'post_card.dart' show openLink;

const claudeCodeUrl = 'https://claude.ai/code';
const intbookCommand = '/intbook next';

/// Said before any book text leaves the phone in Claude Code mode (design §5.2).
const claudeCodePrivacyNotice = "Your books' extracted text is stored in your private GitHub repo intbook-library. "
    'The original PDF and EPUB files never leave this phone.';

/// Claude Code mode setup: GitHub device-flow sign-in (a code typed on github.com; no password in the
/// app), the private library repo, then how to run `/intbook next`.
class GitHubSetup extends StatefulWidget {
  const GitHubSetup({super.key, this.onDone});

  /// Called by "Done" after a successful setup.
  final VoidCallback? onDone;

  @override
  State<GitHubSetup> createState() => _GitHubSetupState();
}

class _GitHubSetupState extends State<GitHubSetup> {
  DeviceCode? _code;
  bool _working = false;
  bool _done = false;
  String? _error;

  Future<void> _signIn() async {
    final state = AppScope.of(context);
    setState(() {
      _working = true;
      _error = null;
      _code = null;
    });
    String? error;
    try {
      final code = await state.startGitHubSignIn();
      if (!mounted) return;
      setState(() => _code = code);
      error = await state.finishGitHubSignIn(code);
    } on GitHubError catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _working = false;
      _error = error;
      _done = error == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (_done) return ClaudeCodeHowTo(onDone: widget.onDone);
    final code = _code;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        'Your own Claude Code writes the posts. IntBook keeps a private GitHub repo, intbook-library, '
        'where it sends your books\' text and Claude Code leaves the posts.',
        style: theme.textTheme.bodyMedium,
      ),
      const SizedBox(height: 12),
      Text(claudeCodePrivacyNotice, style: theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant)),
      const SizedBox(height: 16),
      if (code == null && !_working)
        FilledButton.icon(onPressed: _signIn, icon: const Icon(Icons.login), label: const Text('Sign in with GitHub')),
      if (code != null && _working) ...[
        Text('On GitHub, enter this code:', style: theme.textTheme.bodyMedium),
        const SizedBox(height: 8),
        Center(
          child: SelectableText(code.userCode,
              style: theme.textTheme.displaySmall!.copyWith(fontWeight: FontWeight.w800, letterSpacing: 4, color: scheme.primary)),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: code.userCode)),
              icon: const Icon(Icons.copy),
              label: const Text('Copy code'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              onPressed: () => openLink(Uri.parse(code.verificationUri)),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open GitHub'),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        const Row(children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 12),
          Expanded(child: Text('Waiting for you to approve on GitHub… then IntBook creates your library.')),
        ]),
      ],
      if (code == null && _working) const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!, style: TextStyle(color: scheme.error)),
        const SizedBox(height: 8),
        if (!_working) OutlinedButton(onPressed: _signIn, child: const Text('Try again')),
      ],
    ]);
  }
}

/// After setup, and in Settings: where to run the command.
class ClaudeCodeHowTo extends StatelessWidget {
  const ClaudeCodeHowTo({super.key, this.onDone, this.status});
  final VoidCallback? onDone;

  /// The last sync line, shown when set.
  final String? status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(Icons.check_circle, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(child: Text(status == null ? 'Your library is ready' : 'intbook-library on GitHub', style: theme.textTheme.titleMedium)),
      ]),
      if (status != null && status!.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(status!, style: theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant)),
      ],
      if (status == null) ...[
        const SizedBox(height: 8),
        Text(claudeCodePrivacyNotice, style: theme.textTheme.bodyMedium),
      ],
      const SizedBox(height: 12),
      Text('Open the repo in Claude Code and run:', style: theme.textTheme.bodyMedium),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          const Expanded(child: Text(intbookCommand, style: TextStyle(fontFamily: 'monospace'))),
          IconButton(
            tooltip: 'Copy command',
            icon: const Icon(Icons.copy, size: 20),
            onPressed: () => Clipboard.setData(const ClipboardData(text: intbookCommand)),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Text('Then pull down in the feed to fetch the posts.', style: theme.textTheme.bodySmall),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        OutlinedButton.icon(onPressed: () => openLink(Uri.parse(claudeCodeUrl)), icon: const Icon(Icons.open_in_new), label: const Text('Open Claude Code')),
        if (onDone != null) ...[const SizedBox(width: 8), FilledButton(onPressed: onDone, child: const Text('Done'))],
      ]),
    ]);
  }
}
