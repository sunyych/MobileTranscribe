import 'package:shared_preferences/shared_preferences.dart';

class SettingsRepository {
  static const _speechLocaleKey = 'speech_locale_id';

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
}
