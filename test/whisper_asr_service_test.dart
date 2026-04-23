import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_transcribe/services/whisper_asr_service.dart';

void main() {
  group('whisperLanguageFromLocaleId', () {
    test('maps standard two-letter locales directly', () {
      expect(WhisperAsrService.whisperLanguageFromLocaleId('en-US'), 'en');
      expect(WhisperAsrService.whisperLanguageFromLocaleId('zh-CN'), 'zh');
    });

    test('maps Android Chinese aliases to zh', () {
      expect(
          WhisperAsrService.whisperLanguageFromLocaleId('cmn-Hans-CN'), 'zh');
      expect(WhisperAsrService.whisperLanguageFromLocaleId('zho-Hans'), 'zh');
      expect(
          WhisperAsrService.whisperLanguageFromLocaleId('yue-Hant-HK'), 'zh');
    });

    test('falls back to auto detection for unknown three-letter locales', () {
      expect(WhisperAsrService.whisperLanguageFromLocaleId('fil-PH'), '');
    });
  });

  group('whisperLanguageFromLanguageCodes', () {
    test('keeps a single enabled language as the Whisper hint', () {
      expect(
        WhisperAsrService.whisperLanguageFromLanguageCodes(const ['en']),
        'en',
      );
      expect(
        WhisperAsrService.whisperLanguageFromLanguageCodes(const ['cmn']),
        'zh',
      );
    });

    test('falls back to auto detection for multiple enabled languages', () {
      expect(
        WhisperAsrService.whisperLanguageFromLanguageCodes(
          const ['zh', 'en'],
        ),
        '',
      );
    });
  });
}
