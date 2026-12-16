import 'package:flutter_tts/flutter_tts.dart';

/// One of the phone's text-to-speech voices.
class SpeechVoice {
  const SpeechVoice({required this.name, required this.locale});

  /// Saved as "locale|name"; null if [value] isn't in that form.
  static SpeechVoice? parse(String? value) {
    if (value == null) return null;
    final bar = value.indexOf('|');
    if (bar <= 0 || bar == value.length - 1) return null;
    return SpeechVoice(
      locale: value.substring(0, bar),
      name: value.substring(bar + 1),
    );
  }

  /// The engine's id for the voice, e.g. "en-us-x-tpf-local".
  final String name;

  /// Language tag, e.g. "en-US".
  final String locale;

  String get saved => '$locale|$name';

  /// The voice used until the student picks one: a clear US English voice
  /// ("English (US) – voice 8" on the test phone). If the phone doesn't have
  /// it, the phone's default voice is used instead.
  static const preferred = SpeechVoice(
    name: 'en-us-x-tpc-local',
    locale: 'en-US',
  );

  @override
  bool operator ==(Object other) =>
      other is SpeechVoice && other.name == name && other.locale == locale;

  @override
  int get hashCode => Object.hash(name, locale);
}

/// Speaks warnings aloud using the phone's built-in text-to-speech (spec §6).
abstract class Speaker {
  /// [rate] runs from 0.0 (slowest) to 1.0 (fastest); 0.5 is normal.
  /// [voice] null means the phone's default voice.
  Future<void> speak(String text, {double rate = 0.5, SpeechVoice? voice});

  /// English voices installed on the phone that work without internet.
  Future<List<SpeechVoice>> voices();
}

/// Rewrites [text] so the speech engine reads it as written. "Page 3 may be"
/// is otherwise read as a date: "page the third of May be".
String speakable(String text) => text.replaceAllMapped(
  RegExp(r'(\d+)(\s+)may\b', caseSensitive: false),
  (m) => '${m[1]}${m[2]}might',
);

class TtsSpeaker implements Speaker {
  final FlutterTts _tts = FlutterTts();
  SpeechVoice? _current;
  List<SpeechVoice>? _installed;

  @override
  Future<void> speak(
    String text, {
    double rate = 0.5,
    SpeechVoice? voice,
  }) async {
    try {
      await _tts.stop();
      await _tts.setSpeechRate(rate);
      if (voice != null) {
        final installed = _installed ??= await voices();
        if (!installed.contains(voice)) voice = null;
      }
      if (voice != _current) {
        if (voice == null) {
          await _tts.clearVoice();
        } else {
          await _tts.setVoice({'name': voice.name, 'locale': voice.locale});
        }
        _current = voice;
      }
      await _tts.speak(speakable(text));
    } on Object {
      // Speech is a helpful extra; every message is also shown on screen.
    }
  }

  @override
  Future<List<SpeechVoice>> voices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return const [];
      final voices = <SpeechVoice>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final name = item['name'];
        final locale = item['locale'];
        if (name is! String || locale is! String) continue;
        if (!locale.toLowerCase().startsWith('en')) continue;
        // No internet voices: the app works offline, and nothing about the
        // student's homework should leave the phone this way.
        if (item['network_required'] == '1') continue;
        voices.add(SpeechVoice(name: name, locale: locale));
      }
      voices.sort(
        (a, b) => a.locale == b.locale
            ? a.name.compareTo(b.name)
            : a.locale.compareTo(b.locale),
      );
      return voices;
    } on Object {
      return const [];
    }
  }
}

/// Records what would have been said. Used in tests.
class RecordingSpeaker implements Speaker {
  RecordingSpeaker({this.available = const []});

  final List<SpeechVoice> available;
  final List<String> spoken = [];
  final List<SpeechVoice?> voicesUsed = [];

  @override
  Future<void> speak(
    String text, {
    double rate = 0.5,
    SpeechVoice? voice,
  }) async {
    spoken.add(text);
    voicesUsed.add(voice);
  }

  @override
  Future<List<SpeechVoice>> voices() async => available;
}

/// A friendly name for a voice's language, e.g. "English (US)".
String languageLabel(String locale) {
  final region = locale.split(RegExp('[-_]')).skip(1).firstOrNull;
  return switch (region?.toUpperCase()) {
    'US' => 'English (US)',
    'GB' => 'English (UK)',
    'AU' => 'English (Australia)',
    'CA' => 'English (Canada)',
    'IN' => 'English (India)',
    'IE' => 'English (Ireland)',
    'NZ' => 'English (New Zealand)',
    'ZA' => 'English (South Africa)',
    'NG' => 'English (Nigeria)',
    null => 'English',
    final other => 'English ($other)',
  };
}
