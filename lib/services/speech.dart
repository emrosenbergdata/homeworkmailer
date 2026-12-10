import 'package:flutter_tts/flutter_tts.dart';

/// Speaks warnings aloud using the phone's built-in text-to-speech (spec §6).
abstract class Speaker {
  /// [rate] runs from 0.0 (slowest) to 1.0 (fastest); 0.5 is normal.
  Future<void> speak(String text, {double rate = 0.5});
}

class TtsSpeaker implements Speaker {
  final FlutterTts _tts = FlutterTts();

  @override
  Future<void> speak(String text, {double rate = 0.5}) async {
    try {
      await _tts.stop();
      await _tts.setSpeechRate(rate);
      await _tts.speak(text);
    } on Object {
      // Speech is a helpful extra; every message is also shown on screen.
    }
  }
}

/// Records what would have been said. Used in tests.
class RecordingSpeaker implements Speaker {
  final List<String> spoken = [];

  @override
  Future<void> speak(String text, {double rate = 0.5}) async {
    spoken.add(text);
  }
}
