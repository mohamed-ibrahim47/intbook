import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app/app_state.dart';
import 'app_scope.dart';
import 'fill_status.dart';
import 'settings_screen.dart';

Future<String?> pickBookFile() async {
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf', 'epub']);
  return f?.path;
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key, this.pickFile, this.openSettings});

  /// Injected in tests; the app uses the system file picker.
  final Future<String?> Function()? pickFile;
  final VoidCallback? openSettings;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Library', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: openSettings ?? () => _openSettings(context))],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context),
        icon: const Icon(Icons.add),
        label: const Text('Add book'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
        children: [
          Card(
            child: ListTile(
              leading: Icon(state.claudeCode ? Icons.terminal : state.hasProvider ? Icons.auto_awesome : Icons.key_off_outlined, color: theme.colorScheme.primary),
              title: Text(state.claudeCode
                  ? 'My Claude Code'
                  : !state.hasProvider
                      ? 'No AI key yet'
                      : state.provider == 'claude'
                          ? 'Claude API · ${state.claudeModelName}'
                          : 'Gemini (free)'),
              subtitle: Text(state.claudeCode
                  ? (!state.hasProvider ? 'Sign in to GitHub again in Settings.' : state.ccStatus.isEmpty ? 'intbook-library on GitHub · run /intbook next' : state.ccStatus)
                  : !state.hasProvider
                      ? 'Open Settings to add one.'
                      : state.provider == 'claude'
                          ? state.spentLine
                          : state.quotaLine),
            ),
          ),
          Card(
            child: SwitchListTile(
              secondary: Icon(Icons.history_edu_outlined, color: theme.colorScheme.primary),
              title: const Text('History mode'),
              subtitle: const Text('Adds where ideas came from and why, with web sources when available.'),
              value: state.historyMode,
              onChanged: state.setHistoryMode,
            ),
          ),
          if (state.filling && !state.claudeCode) ...[const SizedBox(height: 10), FillStatus(calm: state.feed.any((f) => !f.seen))],
          const SizedBox(height: 12),
          if (state.books.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text('Add the technical books you want to learn (PDF or EPUB).',
                  textAlign: TextAlign.center, style: theme.textTheme.bodyLarge!.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ),
          for (final b in state.books) ...[_BookTile(b), const SizedBox(height: 10)],
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context) => addBookFlow(context, pickFile: pickFile);

  void _openSettings(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
}

class _BookTile extends StatelessWidget {
  const _BookTile(this.book);
  final BookRow book;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final mapping = book.status != 'ready';
    final status = mapping ? 'Map ${book.mappedChapters} / ${book.chapters} chapters' : '${book.seen} of ${book.concepts} concepts seen';
    final value = mapping
        ? (book.chapters == 0 ? 0.0 : book.mappedChapters / book.chapters)
        : (book.concepts == 0 ? 0.0 : book.seen / book.concepts);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(book.paused ? 'Paused · $status' : status, style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              if (state.bookCostLine(book).isNotEmpty)
                Text(state.bookCostLine(book), style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.primary)),
              const SizedBox(height: 8),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: value, minHeight: 6)),
            ]),
          ),
          const SizedBox(width: 8),
          Switch(value: !book.paused, onChanged: (on) => state.setPaused(book.id, !on)),
        ]),
      ),
    );
  }
}

/// Pick a PDF/EPUB and import it. With [snackbars], progress and the result show in a snackbar
/// (onboarding shows them in place instead). [picked] is false when the reader cancelled.
Future<({bool picked, String? error})> addBookFlow(BuildContext context, {Future<String?> Function()? pickFile, bool snackbars = true}) async {
  final state = AppScope.of(context);
  final messenger = snackbars ? ScaffoldMessenger.of(context) : null;
  final path = await (pickFile ?? pickBookFile)();
  if (path == null) return (picked: false, error: null);
  messenger?.showSnackBar(const SnackBar(content: Text('Reading the book…'), duration: Duration(seconds: 2)));
  final error = await state.addBook(path);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(error ?? 'Added. Building its map…')));
  return (picked: true, error: error);
}
