import 'package:flutter/material.dart';

import '../app/app_state.dart';
import 'app_scope.dart';
import 'key_setup.dart';

/// Settings (design §5.8, opened from Library): AI service and key, post language, history mode,
/// theme, and the library archive.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.onExport, this.onImport});

  /// Export / import hooks (M8 Task 4); null hides nothing, the buttons just do nothing yet.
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
    Widget later(String title, IconData icon) => ListTile(
          enabled: false,
          leading: Icon(icon),
          title: Text(title),
          subtitle: const Text('Coming in a later version'),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 32), children: [
        header('How IntBook writes'),
        Card(
          child: Column(children: [
            ListTile(
              leading: Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
              title: const Text('Gemini (free)'),
              subtitle: Text(state.hasProvider ? 'Your own free Google AI Studio key' : 'Add your key below'),
              trailing: Icon(Icons.radio_button_checked, color: theme.colorScheme.primary),
            ),
            later('Claude API key', Icons.key_outlined),
            later('My Claude Code', Icons.terminal),
          ]),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: state.hasProvider
                ? Row(children: [
                    Icon(Icons.check_circle, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('Key saved')),
                    TextButton(onPressed: () => state.removeKey('gemini'), child: const Text('Remove')),
                  ])
                : const KeySetup(),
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
              onTap: onExport,
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Import library'),
              subtitle: const Text('Replaces the library on this phone.'),
              onTap: onImport,
            ),
          ]),
        ),
      ]),
    );
  }
}
