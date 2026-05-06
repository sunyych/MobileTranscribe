import 'package:shared_preferences/shared_preferences.dart';

class SettingsRepository {
  static const _speechLocaleKey = 'speech_locale_id';
  static const _whisperModelKey = 'whisper_model_id';
  static const _whisperLanguageCodesKey = 'whisper_language_codes';
  static const _inputDeviceIdKey = 'input_device_id';
  static const _inputDeviceLabelKey = 'input_device_label';
  static const _allDayModeKey = 'all_day_mode';

  static const defaultWhisperModelId = 'base';
  static const defaultWhisperLanguageCodes = <String>['zh', 'en'];

  Future<String?> getSpeechLocaleId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_speechLocaleKey);
  }

  Future<void> setSpeechLocaleId(String? localeId) async {
    final prefs = await SharedPreferences.getInstance();
    if (localeId == null || localeId.isEmpty) {
      await prefs.remove(_speechLocaleKey);
    } else {
      await prefs.setString(_speechLocaleKey, localeId);
    }
  }

  Future<String> getWhisperModelId() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_whisperModelKey);
    if (value == null || value.isEmpty) {
      return defaultWhisperModelId;
    }
    return value;
  }

  Future<void> setWhisperModelId(String modelId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_whisperModelKey, modelId);
  }

  Future<List<String>> getWhisperLanguageCodes() async {
    final prefs = await SharedPreferences.getInstance();
    final values = prefs.getStringList(_whisperLanguageCodesKey);
    if (values == null || values.isEmpty) {
      return List<String>.from(defaultWhisperLanguageCodes);
    }
    final normalized = <String>{
      for (final value in values)
        if (value.trim().isNotEmpty) value.trim().toLowerCase(),
    };
    if (normalized.isEmpty) {
      return List<String>.from(defaultWhisperLanguageCodes);
    }
    final sorted = normalized.toList()..sort();
    return sorted;
  }

  Future<void> setWhisperLanguageCodes(Iterable<String> codes) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = <String>{
      for (final code in codes)
        if (code.trim().isNotEmpty) code.trim().toLowerCase(),
    }.toList()
      ..sort();
    await prefs.setStringList(_whisperLanguageCodesKey, normalized);
  }

  Future<InputDevicePreference?> getInputDevicePreference() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_inputDeviceIdKey);
    if (id == null || id.trim().isEmpty) {
      return null;
    }
    return InputDevicePreference(
      id: id,
      label: prefs.getString(_inputDeviceLabelKey) ?? id,
    );
  }

  Future<void> setInputDevicePreference(
    InputDevicePreference? device,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (device == null || device.id.trim().isEmpty) {
      await prefs.remove(_inputDeviceIdKey);
      await prefs.remove(_inputDeviceLabelKey);
      return;
    }
    await prefs.setString(_inputDeviceIdKey, device.id);
    await prefs.setString(_inputDeviceLabelKey, device.label);
  }

  Future<bool> getAllDayMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_allDayModeKey) ?? false;
  }

  Future<void> setAllDayMode(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_allDayModeKey, enabled);
  }
}

class InputDevicePreference {
  const InputDevicePreference({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;
}
