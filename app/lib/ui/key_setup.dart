import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_state.dart';
import '../core/cost.dart';
import 'app_scope.dart';
import 'post_card.dart' show openLink;

/// Google AI Studio's API-key page (design §5.2).
const aiStudioKeyUrl = 'https://aistudio.google.com/apikey';

const geminiPrivacyNotice = "On Google's free tier, text you send may be used to improve Google's products. "
    'Your books are never sent whole, only the pages needed.';

/// The Claude Console's API-key page.
const claudeKeyUrl = 'https://platform.claude.com/settings/keys';

const claudeBillingLine = 'The Claude API is billed separately from a Claude plan.';

const claudeWebSearchLabel = 'Web sources for history cards (billed extra by Anthropic)';

const claudePrivacyNotice = 'Anthropic does not train its models on API data by default. '
    'Your books are never sent whole, only the pages needed.';

/// Key setup in about a minute (design §5.2): open the key page, paste from the clipboard, a zero-token
/// check, then the privacy notice. [provider] 'gemini' or 'claude' (which also picks a model, with no
/// default, and may turn on web search for history cards). Used by onboarding and Settings.
class KeySetup extends StatefulWidget {
  const KeySetup({super.key, this.provider = 'gemini', this.onSaved});

  final String provider;

  /// Called after "OK, continue" on the privacy notice.
  final VoidCallback? onSaved;

  @override
  State<KeySetup> createState() => _KeySetupState();
}

class _KeySetupState extends State<KeySetup> {
  final _field = TextEditingController();
  bool _checking = false;
  KeyResult? _result;
  String? _model;
  bool _web = false;

  bool get _claude => widget.provider == 'claude';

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
    final r = await AppScope.of(context).saveKey(widget.provider, _field.text, model: _claude ? _model : null, webSearch: _web);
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
            Text(_claude ? claudePrivacyNotice : geminiPrivacyNotice, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: widget.onSaved, child: const Text('OK, continue'))),
          ]),
        ),
      );
    }
    final small = theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_claude ? '1. Create a key in the Claude Console and copy it.' : '1. Create a free key in Google AI Studio and copy it.',
          style: theme.textTheme.bodyMedium),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => openLink(Uri.parse(_claude ? claudeKeyUrl : aiStudioKeyUrl)),
        icon: const Icon(Icons.open_in_new),
        label: Text(_claude ? 'Get a key' : 'Get my free key'),
      ),
      if (_claude) ...[
        const SizedBox(height: 6),
        Text(claudeBillingLine, style: small),
        const SizedBox(height: 16),
        Text('2. Pick a model.', style: theme.textTheme.bodyMedium),
        ClaudeModelList(selected: _model, onPick: (m) => setState(() => _model = m)),
      ],
      const SizedBox(height: 16),
      Text(_claude ? '3. Come back and paste it here.' : '2. Come back and paste it here.', style: theme.textTheme.bodyMedium),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _field,
            obscureText: false,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(hintText: _claude ? 'sk-ant-…' : 'AIza…', border: const OutlineInputBorder(), isDense: true),
          ),
        ),
        const SizedBox(width: 8),
        TextButton(onPressed: _paste, child: const Text('Paste key')),
      ]),
      if (_claude)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _web,
          onChanged: (v) => setState(() => _web = v),
          title: Text(claudeWebSearchLabel, style: theme.textTheme.bodyMedium),
        ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _checking || (_claude && _model == null) ? null : _check,
        child: Text(_checking ? 'Checking…' : 'Check and save'),
      ),
      if (r != null) ...[
        const SizedBox(height: 8),
        Text(r.message, style: theme.textTheme.bodyMedium!.copyWith(color: scheme.error)),
      ],
    ]);
  }
}

/// The Claude models, each with a rough price for a 300-page book; [selected] null shows none picked.
class ClaudeModelList extends StatelessWidget {
  const ClaudeModelList({super.key, required this.selected, required this.onPick});

  final String? selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final models = AppScope.of(context).services.models.claudeModels;
    return Column(children: [
      for (final e in models.entries)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(e.key == selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: e.key == selected ? scheme.primary : null),
          title: Text(e.value.name),
          subtitle: Text('≈ ${money(estimateBook(300, e.value.inPerM, e.value.outPerM))} per 300-page book'),
          onTap: () => onPick(e.key),
        ),
    ]);
  }
}
