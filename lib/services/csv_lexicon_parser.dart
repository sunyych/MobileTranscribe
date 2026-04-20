import 'package:csv/csv.dart';

import '../data/lexicon_entry.dart';

/// Parses CSV rows into lexicon entries.
class CsvLexiconParser {
  const CsvLexiconParser();

  List<LexiconEntry> parse(String raw) {
    final rows = const CsvToListConverter(
      shouldParseNumbers: false,
    ).convert(raw.trim());
    if (rows.isEmpty) {
      return const [];
    }

    var startRow = 0;
    int? patternIdx;
    int? replacementIdx;

    final headerCells = rows.first.map((e) => e.toString().toLowerCase().trim()).toList();
    if (_looksLikeHeader(headerCells)) {
      patternIdx = _columnIndex(headerCells, const [
        'pattern',
        'wrong',
        'from',
        'heard',
      ]);
      replacementIdx = _columnIndex(headerCells, const [
        'replacement',
        'correct',
        'to',
        'canonical',
      ]);
      startRow = 1;
    }

    final out = <LexiconEntry>[];
    for (var r = startRow; r < rows.length; r++) {
      final row = rows[r];
      if (patternIdx != null &&
          replacementIdx != null &&
          patternIdx < row.length &&
          replacementIdx < row.length) {
        final p = row[patternIdx].toString().trim();
        final q = row[replacementIdx].toString().trim();
        if (p.isNotEmpty && q.isNotEmpty) {
          out.add(LexiconEntry(pattern: p, replacement: q, priority: 5));
        }
        continue;
      }

      final cells = row
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (cells.length >= 2) {
        out.add(
          LexiconEntry(pattern: cells[0], replacement: cells[1], priority: 5),
        );
      } else if (cells.length == 1) {
        final phrase = cells[0];
        out.add(LexiconEntry(pattern: phrase, replacement: phrase, priority: 5));
      }
    }
    return out;
  }

  bool _looksLikeHeader(List<String> cells) {
    if (cells.isEmpty) {
      return false;
    }
    for (final c in cells) {
      if (_columnIndex([c], const [
            'pattern',
            'replacement',
            'wrong',
            'correct',
            'from',
            'to',
            'heard',
            'canonical',
          ]) !=
          null) {
        return true;
      }
    }
    return false;
  }

  int? _columnIndex(List<String> header, List<String> names) {
    for (var i = 0; i < header.length; i++) {
      if (names.contains(header[i])) {
        return i;
      }
    }
    return null;
  }
}
