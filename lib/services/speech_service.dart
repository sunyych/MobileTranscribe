import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Thin wrapper around the plugin singleton used by capture and settings.
class SpeechService {
  SpeechService() : _speech = SpeechToText();

  final SpeechToText _speech;

  SpeechToText get engine => _speech;

  Future<bool> ensureInitialized({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  }) async {
    return _speech.initialize(
      onStatus: onStatus ?? (_) {},
      onError: onError ?? (_) {},
      debugLogging: false,
    );
  }

  Future<List<LocaleName>> loadLocales() async {
    return _speech.locales();
  }
}
