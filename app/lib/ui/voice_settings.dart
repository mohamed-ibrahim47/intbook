import 'package:flutter/material.dart';

import '../app/natural_voice.dart';
import 'app_scope.dart';

/// Settings › Reel voice: download, pick a speaker, go back to the phone's voice, delete.
class VoiceSettings extends StatelessWidget {
  const VoiceSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final v = state.voice;
    final theme = Theme.of(context);
    return Column(children: [
      switch (v.status) {
        VoiceStatus.none => ListTile(
            leading: Icon(Icons.record_voice_over_outlined, color: theme.colorScheme.primary),
            title: const Text('Natural voice'),
            subtitle: Text(v.error.isNotEmpty ? v.error : 'Sounds human, in English and Arabic. One ${v.sizeText} download, then works offline.'),
            trailing: FilledButton(onPressed: v.download, child: const Text('Download')),
          ),
        VoiceStatus.downloading => ListTile(
            leading: Icon(Icons.downloading, color: theme.colorScheme.primary),
            title: Text('Downloading the voice, ${(v.progress * 100).floor()}%'),
            subtitle: Padding(padding: const EdgeInsets.only(top: 8), child: LinearProgressIndicator(value: v.progress, minHeight: 4)),
            trailing: TextButton(onPressed: v.cancel, child: const Text('Stop')),
          ),
        VoiceStatus.ready => SwitchListTile(
            title: const Text('Natural voice'),
            subtitle: Text(v.on ? 'Reels are read on this phone, offline.' : "Off: reels use the phone's own voice."),
            value: v.on,
            onChanged: v.setOn,
          ),
      },
      if (v.status == VoiceStatus.ready)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
          child: Row(children: [
            Expanded(
              child: DropdownButton<int>(
                isExpanded: true,
                value: v.speaker,
                items: [for (final (i, n) in speakerNames.indexed) DropdownMenuItem(value: i, child: Text(n))],
                onChanged: v.on
                    ? (n) async {
                        await v.setSpeaker(n!);
                        await state.narrator.stop();
                        await state.narrator.speak(
                            state.language == 'ar' ? 'مرحبا، سأقرأ لك المقاطع بهذا الصوت.' : 'Hello, I will read your reels with this voice.', state.language);
                      }
                    : null,
              ),
            ),
            TextButton(onPressed: state.removeVoice, child: const Text('Delete')),
          ]),
        ),
    ]);
  }
}

/// One line on a reel while the natural voice is not on the phone yet.
class VoiceOffer extends StatelessWidget {
  const VoiceOffer({super.key});

  @override
  Widget build(BuildContext context) {
    final v = AppScope.of(context).voice;
    final busy = v.status == VoiceStatus.downloading;
    if (!busy && !v.offer) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 64, 0),
      child: Row(children: [
        Flexible(
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38)),
            onPressed: busy ? null : v.download,
            icon: const Icon(Icons.record_voice_over_outlined, size: 18, color: Colors.white),
            label: Text(
              busy
                  ? 'Downloading the voice, ${(v.progress * 100).floor()}%'
                  : v.error.isNotEmpty
                      ? 'Voice download stopped. Try again'
                      : 'Get a natural voice (${v.sizeText})',
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
        if (!busy) IconButton(tooltip: 'Not now', onPressed: v.hideOffer, icon: const Icon(Icons.close, size: 18, color: Colors.white70)),
      ]),
    );
  }
}
