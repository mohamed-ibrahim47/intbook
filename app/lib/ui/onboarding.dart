import 'package:flutter/material.dart';

import 'app_scope.dart';
import 'key_setup.dart';
import 'settings_screen.dart' show claudeCodeChoice;
import 'library_screen.dart' show addBookFlow;
import 'logo.dart';

/// First run (design §5.2): welcome → "How should IntBook write?" → key → first book → language and
/// history mode → start reading. Steps are buttons only (no swiping past a step by accident).
class Onboarding extends StatefulWidget {
  const Onboarding({super.key, this.pickFile});

  /// Book picker (tests pass a fake).
  final Future<String?> Function()? pickFile;

  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int _step = 0;
  bool _bookAdded = false;
  bool _adding = false;
  String? _bookError;

  void _next() => setState(() => _step++);

  /// The key step keeps KeySetup on screen from the moment it shows until "OK, continue" on the
  /// privacy notice: saving a key flips hasProvider (and notifies) before the notice appears.
  bool _keyFlow = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    if (_step == 2 && !state.hasProvider) _keyFlow = true;
    final claude = !state.claudeCode && state.provider == 'claude';
    Widget radio(bool on) => Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: on ? theme.colorScheme.primary : null);
    Widget page({required String title, String? text, required List<Widget> body, required List<Widget> actions}) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: theme.textTheme.headlineSmall!.copyWith(fontWeight: FontWeight.w800)),
            if (text != null) ...[const SizedBox(height: 8), Text(text, style: theme.textTheme.bodyLarge)],
            const SizedBox(height: 24),
            Expanded(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body))),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
          ]),
        );

    final pages = <Widget>[
      // 0. Welcome
      Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const IntBookLogo(size: 96),
          const SizedBox(height: 24),
          Text('IntBook', style: theme.textTheme.headlineMedium!.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Text('Learn the technical books you own, one short post at a time, in the order the ideas build on each other.',
              textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 32),
          FilledButton(onPressed: _next, child: const Text('Start')),
        ]),
      ),
      // 1. Choice
      page(
        title: 'How should IntBook write?',
        text: 'IntBook uses an AI service you choose to turn your books into posts.',
        body: [
          Card(
            child: Column(children: [
              ListTile(
                leading: Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
                title: const Text('Gemini (free)'),
                subtitle: const Text('Your own free Google AI Studio key. About a minute to set up.'),
                trailing: radio(!claude),
                onTap: claude ? () => state.chooseProvider('gemini') : null,
              ),
              ListTile(
                leading: Icon(Icons.key_outlined, color: theme.colorScheme.primary),
                title: const Text('Claude API key'),
                subtitle: const Text('Your own Anthropic key, paid per use. Better posts for dense books.'),
                trailing: radio(claude),
                onTap: claude ? null : () => state.chooseProvider('claude'),
              ),
              claudeCodeChoice(context, onSetUp: () => setState(() => _step = 3)), // signed in: on to the first book
            ]),
          ),
        ],
        actions: [FilledButton(onPressed: _next, child: const Text('Next'))],
      ),
      // 2. Key
      page(
        title: claude ? 'Your Claude API key' : 'Your free Gemini key',
        body: [
          if (state.hasProvider && !_keyFlow)
            Card(
              child: ListTile(leading: Icon(Icons.check_circle, color: theme.colorScheme.primary), title: const Text('Key saved')),
            )
          else
            KeySetup(key: ValueKey(state.provider), provider: claude ? 'claude' : 'gemini', onSaved: () {
              _keyFlow = false;
              _next();
            }),
        ],
        actions: [
          if (state.hasProvider && !_keyFlow) FilledButton(onPressed: _next, child: const Text('Next')) else TextButton(onPressed: _next, child: const Text('Later')),
        ],
      ),
      // 3. First book
      page(
        title: 'Add your first book',
        text: 'A PDF or EPUB of a technical book you own. It stays on this phone; only the pages needed are sent to the AI.',
        body: [
          FilledButton.icon(
            onPressed: _adding
                ? null
                : () async {
                    setState(() => _adding = true);
                    final r = await addBookFlow(context, pickFile: widget.pickFile, snackbars: false);
                    if (!mounted) return;
                    setState(() {
                      _adding = false;
                      _bookError = r.error;
                      _bookAdded |= r.picked && r.error == null;
                    });
                  },
            icon: const Icon(Icons.add),
            label: Text(_adding ? 'Reading the book…' : 'Add book'),
          ),
          if (_bookError != null) ...[
            const SizedBox(height: 12),
            Text(_bookError!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (_bookAdded) ...[
            const SizedBox(height: 12),
            Row(children: [Icon(Icons.check_circle, color: theme.colorScheme.primary), const SizedBox(width: 8), const Text('Added. Its map is being built.')]),
          ],
        ],
        actions: [_bookAdded ? FilledButton(onPressed: _next, child: const Text('Next')) : TextButton(onPressed: _next, child: const Text('Later'))],
      ),
      // 4. Language and history
      page(
        title: 'A few choices',
        text: 'You can change these any time in Settings.',
        body: [
          Card(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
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
              SwitchListTile(
                title: const Text('History mode'),
                subtitle: const Text('Also show where ideas came from and why.'),
                value: state.historyMode,
                onChanged: state.setHistoryMode,
              ),
            ]),
          ),
        ],
        actions: [FilledButton(onPressed: state.finishOnboarding, child: const Text('Start reading'))],
      ),
    ];
    return Scaffold(body: SafeArea(child: pages[_step]));
  }
}
