import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../services/services.dart';
import '../../state/app_state.dart';

/// Speaks [text] aloud if spoken warnings are turned on. Callers must also
/// show the text on screen (spec §6: never rely on audio alone).
void announce(BuildContext context, String text) => announcer(context)(text);

/// [announce], ready to use after [context] may have gone (e.g. after a
/// screen that was pushed on top closes).
void Function(String text) announcer(BuildContext context) {
  final state = context.read<AppState>();
  final speaker = context.read<Services>().speaker;
  return (text) {
    if (!state.voiceEnabled) return;
    speaker.speak(text, rate: state.speechRate, voice: state.speechVoice);
  };
}
