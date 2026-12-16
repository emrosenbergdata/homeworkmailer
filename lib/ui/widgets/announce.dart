import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../services/services.dart';
import '../../state/app_state.dart';

/// Speaks [text] aloud if spoken warnings are turned on. Callers must also
/// show the text on screen (spec §6: never rely on audio alone).
void announce(BuildContext context, String text) {
  final state = context.read<AppState>();
  if (!state.voiceEnabled) return;
  context.read<Services>().speaker.speak(
    text,
    rate: state.speechRate,
    voice: state.speechVoice,
  );
}
