import '../data/lexicon_entry.dart';

/// Applies user lexicon with longest-pattern-first replacement.
class GlossaryService {
  const GlossaryService();

  String apply(String input, List<LexiconEntry> entries) {
    if (input.isEmpty || entries.isEmpty) {
      return input;
    }
    final sorted = [...entries]
      ..sort((a, b) => b.pattern.length.compareTo(a.pattern.length));
    var out = input;
    for (final e in sorted) {
      final p = e.pattern;
      if (p.isEmpty) {
        continue;
      }
      out = out.split(p).join(e.replacement);
    }
    return out;
  }
}
