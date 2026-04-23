import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Thin wrapper around the plugin singleton used by capture and settings.
class SpeechService {
  SpeechService() : _speech = SpeechToText();

  final SpeechToText _speech;
  final Set<void Function(String status)> _statusListeners = {};
  final Set<void Function(SpeechRecognitionError error)> _errorListeners = {};

  SpeechToText get engine => _speech;

  void addStatusListener(void Function(String status) listener) {
    _statusListeners.add(listener);
  }

  void removeStatusListener(void Function(String status) listener) {
    _statusListeners.remove(listener);
  }

  void addErrorListener(void Function(SpeechRecognitionError error) listener) {
    _errorListeners.add(listener);
  }

  void removeErrorListener(
    void Function(SpeechRecognitionError error) listener,
  ) {
    _errorListeners.remove(listener);
  }

  Future<bool> ensureInitialized({
    void Function(String status)? onStatus,
    void Function(SpeechRecognitionError error)? onError,
  }) async {
    if (onStatus != null) {
      addStatusListener(onStatus);
    }
    if (onError != null) {
      addErrorListener(onError);
    }
    if (_speech.isAvailable) {
      return true;
    }
    return _speech.initialize(
      onStatus: _notifyStatus,
      onError: _notifyError,
      debugLogging: false,
    );
  }

  Future<List<LocaleName>> loadLocales() async {
    return _speech.locales();
  }

  void _notifyStatus(String status) {
    for (final listener in List<void Function(String status)>.from(
      _statusListeners,
    )) {
      listener(status);
    }
  }

  void _notifyError(SpeechRecognitionError error) {
    for (final listener
        in List<void Function(SpeechRecognitionError error)>.from(
      _errorListeners,
    )) {
      listener(error);
    }
  }
}
