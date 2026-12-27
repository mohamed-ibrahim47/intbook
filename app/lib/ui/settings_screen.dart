import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app/app_state.dart';
import 'app_scope.dart';
import 'github_setup.dart';
import 'key_setup.dart';
import 'voice_settings.dart';

/// Saves the archive where the reader picks (system "save as"). Replaced in tests.
Future<Uri?> defaultSaveArchiveFile(String name, Uint8List bytes) => FilePicker.saveFile(fileName: name, bytes: bytes);
Future<Uri?> Function(String name, Uint8List bytes) saveArchiveFile = defaultSaveArchiveFile;

/// Picks an archive and reads it; null when cancelled. Replaced in tests.
Future<List<int>?> defaultPickArchiveFile() async {
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['zip']);
  final path = f?.path;
  return path == null ? null : File(path).readAsBytes();
}

Future<List<int>?> Function() pickArchiveFile = defaultPickArchiveFile;

Future<void> exportLibraryFlow(BuildContext context) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final now = state.services.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final name = 'intbook-library-${now.year}-${two(now.month)}-${two(now.day)}.zip';
  try {
    final bytes = await _withProgress(context, 'Packing your library…', state.exportBytes);
    final where = await saveArchiveFile(name, bytes);
    if (where != null) messenger.showSnackBar(const SnackBar(content: Text('Library exported.')));
  } on Object {
    messenger.showSnackBar(const SnackBar(content: Text("Couldn't export the library. Try again.")));
  }
}

/// A dialog that can't be dismissed while [work] runs, so a second tap can't start it again.
Future<T> _withProgress<T>(BuildContext context, String label, Future<T> Function() work) async {
  final nav = Navigator.of(context, rootNavigator: true);
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
          const SizedBox(width: 16),
          Expanded(child: Text(label)),
        ]),
      ),
    ),
  ));
  try {
    return await work();
  } finally {
    nav.pop();
  }
}

Future<void> importLibraryFlow(BuildContext context) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final sure = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Import a library?'),
      content: const Text('This replaces the library on this phone: books, progress and posts.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Replace')),
      ],
    ),
  );
  if (sure != true || !context.mounted) return;
  final List<int>? bytes;
  try {
    bytes = await pickArchiveFile();
  } on Object {
    messenger.showSnackBar(const SnackBar(content: Text("Couldn't read that file.")));
    return;
  }
  if (bytes == null || !context.mounted) return;
  final message = await _withProgress(context, 'Importing the library…', () => state.importBytes(bytes!));
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

/// Settings (design §5.8, opened from Library): AI service and key, post language, history mode,
/// theme, and the library archive.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.onExport, this.onImport});

  /// Export / import actions; null uses the standard flows.
  final VoidCallback? onExport;
  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    Widget header(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(t.toUpperCase(), style: theme.textTheme.labelSmall!.copyWith(color: theme.colorScheme.onSurfaceVariant, letterSpacing: 0.8)),
        );
    final gemini = !state.claudeCode && state.provider != 'claude';
    final claude = !state.claudeCode && state.provider == 'claude';
    Widget radio(bool on) => Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: on ? theme.colorScheme.primary : null);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 32), children: [
        header('How IntBook writes'),
        Card(
          child: Column(children: [
            ListTile(
              leading: Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
              title: const Text('Gemini (free)'),
              subtitle: Text(!gemini
                  ? 'Tap to write with Gemini again'
                  : state.hasProvider
                      ? 'Your own free Google AI Studio key'
                      : 'Add your key below'),
              trailing: radio(gemini),
              onTap: gemini ? null : state.useGemini,
            ),
            ListTile(
              leading: Icon(Icons.key_outlined, color: theme.colorScheme.primary),
              title: const Text('Claude API key'),
              subtitle: Text(claude && state.claudeModelName.isNotEmpty ? 'Model: ${state.claudeModelName}' : 'Your own Anthropic key, paid per use'),
              trailing: radio(claude),
              onTap: claude ? null : () => state.chooseProvider('claude'),
            ),
            claudeCodeChoice(context),
          ]),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: !state.claudeCode
                ? _KeyCard(key: ValueKey(state.provider), provider: claude ? 'claude' : 'gemini')
                : state.hasProvider
                    ? ClaudeCodeHowTo(status: state.ccStatus)
                    : const GitHubSetup(), // signed out (token revoked, or a library restored on a new phone)
          ),
        ),
        header('Posts'),
        Card(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(children: [
                const Expanded(child: Text('Language of new posts')),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ar', label: Text('Arabic'))],
                  selected: {state.language},
                  onSelectionChanged: (v) => state.setLanguage(v.first),
                ),
              ]),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(alignment: Alignment.centerLeft, child: Text('Code and technical terms stay in English. Old posts keep their language.')),
            ),
            SwitchListTile(
              title: const Text('History mode'),
              subtitle: const Text('Where ideas came from and why, with web sources when available.'),
              value: state.historyMode,
              onChanged: state.setHistoryMode,
            ),
          ]),
        ),
        header('Reel voice'),
        const Card(child: VoiceSettings()),
        header('Appearance'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<ThemeChoice>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeChoice.system, label: Text('System')),
                ButtonSegment(value: ThemeChoice.dark, label: Text('Dark')),
                ButtonSegment(value: ThemeChoice.light, label: Text('Light')),
              ],
              selected: {state.themeChoice},
              onSelectionChanged: (v) => state.setTheme(v.first),
            ),
          ),
        ),
        header('Your data'),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Export library'),
              subtitle: const Text('Books, progress and posts in one file. Keys are never included.'),
              onTap: onExport ?? () => exportLibraryFlow(context),
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Import library'),
              subtitle: const Text('Replaces the library on this phone.'),
              onTap: onImport ?? () => importLibraryFlow(context),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// "Key saved · Remove", or the key setup. Once the setup shows it stays until "OK, continue" on the
/// privacy notice: saving a key flips hasProvider (and notifies) before the notice appears.
class _KeyCard extends StatefulWidget {
  const _KeyCard({super.key, required this.provider});

  final String provider;

  @override
  State<_KeyCard> createState() => _KeyCardState();
}

class _KeyCardState extends State<_KeyCard> {
  bool _settingUp = false;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    if (!state.hasProvider) _settingUp = true;
    if (_settingUp) return KeySetup(provider: widget.provider, onSaved: () => setState(() => _settingUp = false));
    final saved = Row(children: [
      Icon(Icons.check_circle, color: theme.colorScheme.primary),
      const SizedBox(width: 8),
      const Expanded(child: Text('Key saved')),
      TextButton(onPressed: () => state.removeKey(widget.provider), child: const Text('Remove')),
    ]);
    if (widget.provider != 'claude') return saved;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      saved,
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: Text('Model: ${state.claudeModelName}', style: theme.textTheme.bodyMedium)),
        TextButton(onPressed: () => _changeModel(context), child: const Text('Change model')),
      ]),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: state.claudeWebSearch,
        onChanged: state.setClaudeWebSearch,
        title: Text(claudeWebSearchLabel, style: theme.textTheme.bodyMedium),
      ),
    ]);
  }

  Future<void> _changeModel(BuildContext context) async {
    final state = AppScope.of(context);
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Claude model'),
        content: SingleChildScrollView(child: ClaudeModelList(selected: state.claudeModel, onPick: (m) => Navigator.of(c).pop(m))),
      ),
    );
    if (picked != null && picked != state.claudeModel) await state.setClaudeModel(picked);
  }
}

/// "My Claude Code" in the list of AI services: disabled until the GitHub app is registered
/// (client id), selected in Claude Code mode, otherwise it opens the GitHub sign-in.
Widget claudeCodeChoice(BuildContext context, {VoidCallback? onSetUp}) {
  final state = AppScope.of(context);
  final theme = Theme.of(context);
  if (state.services.githubClientId.isEmpty) {
    return const ListTile(enabled: false, leading: Icon(Icons.terminal), title: Text('My Claude Code'), subtitle: Text('Needs setup at release'));
  }
  return ListTile(
    leading: Icon(Icons.terminal, color: theme.colorScheme.primary),
    title: const Text('My Claude Code'),
    subtitle: const Text('Your Claude plan writes the posts, through a private GitHub repo'),
    trailing: state.claudeCode ? Icon(Icons.radio_button_checked, color: theme.colorScheme.primary) : const Icon(Icons.radio_button_unchecked),
    onTap: state.claudeCode
        ? null
        : () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (c) => Scaffold(
                appBar: AppBar(title: const Text('My Claude Code')),
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: GitHubSetup(onDone: () {
                    Navigator.of(c).pop();
                    onSetUp?.call();
                  }),
                ),
              ),
            )),
  );
}
