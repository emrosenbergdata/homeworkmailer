import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/submission_validation.dart';
import '../../services/services.dart';
import '../../state/app_state.dart';
import '../theme.dart';

/// Spoken warnings on/off and speed (spec §6).
class VoiceScreen extends StatelessWidget {
  const VoiceScreen({super.key});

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
            Text('Speaking speed', style: Theme.of(context).textTheme.titleMedium),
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
                      )
                  : null,
              icon: const Icon(Icons.volume_up),
              label: const Text('Test the voice'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Volume follows the phone’s media volume.',
            ),
          ],
        ),
      ),
    );
  }
}
