import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_state.dart';
import 'app_scope.dart';
import 'post_card.dart' show openLink;

/// Google AI Studio's API-key page (design §5.2).
const aiStudioKeyUrl = 'https://aistudio.google.com/apikey';

const geminiPrivacyNotice = "On Google's free tier, text you send may be used to improve Google's products. "
    'Your books are never sent whole, only the pages needed.';

/// Gemini key in about a minute (design §5.2): open AI Studio, paste from the clipboard, a zero-token
/// check, then the privacy notice. Used by onboarding and Settings.
class KeySetup extends StatefulWidget {
  const KeySetup({super.key, this.onSaved});

  /// Called after "OK, continue" on the privacy notice.
  final VoidCallback? onSaved;

  @override
  State<KeySetup> createState() => _KeySetupState();
}

class _KeySetupState extends State<KeySetup> {
  final _field = TextEditingController();
  bool _checking = false;
  KeyResult? _result;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = cleanKey(data?.text ?? '');
    if (text.isNotEmpty) setState(() => _field.text = text);
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _result = null;
    });
    final r = await AppScope.of(context).saveKey('gemini', _field.text);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = _result;
    if (r != null && r.ok) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Icon(Icons.check_circle, color: scheme.primary), const SizedBox(width: 8), Text(r.message, style: theme.textTheme.titleMedium)]),
            const SizedBox(height: 12),
            Text(geminiPrivacyNotice, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: widget.onSaved, child: const Text('OK, continue'))),
          ]),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('1. Create a free key in Google AI Studio and copy it.', style: theme.textTheme.bodyMedium),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => openLink(Uri.parse(aiStudioKeyUrl)),
        icon: const Icon(Icons.open_in_new),
        label: const Text('Get my free key'),
      ),
      const SizedBox(height: 16),
      Text('2. Come back and paste it here.', style: theme.textTheme.bodyMedium),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _field,
            obscureText: false,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(hintText: 'AIza…', border: OutlineInputBorder(), isDense: true),
          ),
        ),
        const SizedBox(width: 8),
        TextButton(onPressed: _paste, child: const Text('Paste key')),
      ]),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _checking ? null : _check,
        child: Text(_checking ? 'Checking…' : 'Check and save'),
      ),
      if (r != null) ...[
        const SizedBox(height: 8),
        Text(r.message, style: theme.textTheme.bodyMedium!.copyWith(color: scheme.error)),
      ],
    ]);
  }
}
