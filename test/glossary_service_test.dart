import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_transcribe/data/lexicon_entry.dart';
import 'package:mobile_transcribe/services/glossary_service.dart';

void main() {
  const svc = GlossaryService();

  test('applies longest pattern first', () {
    final entries = [
      LexiconEntry(pattern: 'ab', replacement: 'X', priority: 1),
      LexiconEntry(pattern: 'abc', replacement: 'Y', priority: 1),
    ];
    expect(svc.apply('say abc aloud', entries), 'say Y aloud');
  });

  test('handles empty input', () {
    expect(svc.apply('', const []), '');
  });
}
