import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/submission_validation.dart';
import '../../services/services.dart';
import '../../services/speech.dart';
import '../../state/app_state.dart';
import '../theme.dart';

/// Spoken warnings on/off, voice and speed (spec §6).
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key});

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> {
  static const _sample = 'Page 3 may be a repeat of page 1.';

  late final Future<List<SpeechVoice>> _voices = context
      .read<Services>()
      .speaker
      .voices();

  void _choose(SpeechVoice? voice) {
    final state = context.read<AppState>();
    state.setSpeechVoice(voice);
    context.read<Services>().speaker.speak(
      _sample,
      rate: state.speechRate,
      voice: voice,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Voice & Accessibility')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kGap),
          children: [
            SwitchListTile(
              title: const Text('Spoken warnings'),
              subtitle: const Text(
                'Read warnings aloud, such as when the page count is wrong. '
                'Warnings are always shown on screen too.',
              ),
              value: state.voiceEnabled,
              onChanged: state.setVoiceEnabled,
            ),
            const SizedBox(height: kGap),
            Text('Voice', style: Theme.of(context).textTheme.titleMedium),
            const Text('Tap a voice to hear it.'),
            FutureBuilder<List<SpeechVoice>>(
              future: _voices,
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(kGap),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final voices = snapshot.data!;
                final counts = <String, int>{};
                return Column(
                  children: [
                    _VoiceTile(
                      label: 'Phone’s default voice',
                      // Also when the chosen voice isn't on this phone.
                      selected: !voices.contains(state.speechVoice),
                      enabled: state.voiceEnabled,
                      onTap: () => _choose(null),
                    ),
                    for (final voice in voices)
                      _VoiceTile(
                        label:
                            '${languageLabel(voice.locale)} – voice '
                            '${counts[voice.locale] = (counts[voice.locale] ?? 0) + 1}',
                        selected: state.speechVoice == voice,
                        enabled: state.voiceEnabled,
                        onTap: () => _choose(voice),
                      ),
                    if (voices.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'No other voices were found. More can be added in '
                          'the phone’s Settings → General management → '
                          'Text-to-speech output.',
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: kGap),
            Text(
              'Speaking speed',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Slider(
              value: state.speechRate,
              min: 0.2,
              max: 0.8,
              divisions: 6,
              label: state.speechRate < 0.45
                  ? 'Slower'
                  : state.speechRate > 0.55
                  ? 'Faster'
                  : 'Normal',
              onChanged: state.voiceEnabled ? state.setSpeechRate : null,
            ),
            const SizedBox(height: kGap),
            OutlinedButton.icon(
              onPressed: state.voiceEnabled
                  ? () => context.read<Services>().speaker.speak(
                      spokenPageCountMessage,
                      rate: state.speechRate,
                      voice: state.speechVoice,
                    )
                  : null,
              icon: const Icon(Icons.volume_up),
              label: const Text('Test the voice'),
            ),
            const SizedBox(height: 8),
            const Text('Volume follows the phone’s media volume.'),
          ],
        ),
      ),
    );
  }
}

class _VoiceTile extends StatelessWidget {
  const _VoiceTile({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: ListTile(
        enabled: enabled,
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        ),
        title: Text(label),
        trailing: const Icon(Icons.volume_up),
        onTap: onTap,
      ),
    );
  }
}
